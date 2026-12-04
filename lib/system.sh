system_install() {
  info "Ranking mirrors"
  rank_mirrors

  # These must exist before the kernel builds its first initramfs.
  install -d /mnt/etc/mkinitcpio.conf.d
  echo "KEYMAP=us" > /mnt/etc/vconsole.conf
  local kms="kms" crypt=""
  (( NVIDIA_ONLY )) && kms=""
  (( ENCRYPT )) && crypt="sd-encrypt"
  echo "HOOKS=(base systemd autodetect microcode modconf $kms keyboard sd-vconsole block $crypt filesystems fsck)" \
    > /mnt/etc/mkinitcpio.conf.d/arch-setup.conf

  info "Installing packages"
  pacstrap -K /mnt "${PKGS[@]}"
  genfstab -U /mnt >> /mnt/etc/fstab
}

kernel_cmdline() {
  local base="rootflags=subvol=@ rw quiet"
  if (( ENCRYPT )); then
    echo "rd.luks.name=$(blkid -s UUID -o value "$ROOT_PART")=cryptroot rd.luks.options=discard root=/dev/mapper/cryptroot $base"
  else
    echo "root=UUID=$(blkid -s UUID -o value "$ROOT_DEV") $base"
  fi
}

# Add a menu entry for Windows if its boot manager is on any other EFI partition.
windows_entry() {
  local p tmp
  tmp=$(mktemp -d)
  while read -r p; do
    [[ $p == "$ESP" ]] && continue
    mount -o ro "$p" "$tmp" 2>/dev/null || continue
    if [[ -f $tmp/EFI/Microsoft/Boot/bootmgfw.efi ]]; then
      printf '\n/Windows\n    protocol: efi\n    path: guid(%s):/EFI/Microsoft/Boot/bootmgfw.efi\n' \
        "$(blkid -s PARTUUID -o value "$p")"
      umount "$tmp"; break
    fi
    umount "$tmp"
  done < <(lsblk -rpno NAME,FSTYPE | awk '$2=="vfat"{print $1}')
  rmdir "$tmp"
}

install_bootloader() {
  info "Installing Limine"
  install -Dm644 /mnt/usr/share/limine/BOOTX64.EFI /mnt/boot/EFI/limine/BOOTX64.EFI
  install -Dm644 /mnt/usr/share/limine/BOOTX64.EFI /mnt/boot/EFI/BOOT/BOOTX64.EFI
  {
    cat <<CONF
timeout: 3

/Arch Linux
    protocol: linux
    path: boot():/vmlinuz-linux
    cmdline: $(kernel_cmdline)
    module_path: boot():/initramfs-linux.img
CONF
    windows_entry
  } > /mnt/boot/limine.conf

  install -d /mnt/etc/pacman.d/hooks
  cat > /mnt/etc/pacman.d/hooks/99-limine.hook <<'HOOK'
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = limine

[Action]
Description = Updating Limine on the EFI partition
When = PostTransaction
Exec = /bin/sh -c 'cp /usr/share/limine/BOOTX64.EFI /boot/EFI/limine/ && cp /usr/share/limine/BOOTX64.EFI /boot/EFI/BOOT/'
HOOK

  efibootmgr --create --disk "$DISK" --part "$ESP_NUM" \
    --label "Arch Linux (Limine)" --loader '\EFI\limine\BOOTX64.EFI' --unicode
}

system_configure() {
  info "Configuring the system"
  network_persist
  rm -rf /mnt/opt/arch-setup
  cp -r "$ROOT_DIR" /mnt/opt/arch-setup
  (
    umask 077
    declare -p HOST USERNAME TIMEZONE KB_LAYOUTS TERMINAL FILEMANAGER AUTOLOGIN NVIDIA_ONLY \
      > /mnt/root/arch-setup.env
  )
  arch-chroot /mnt bash /opt/arch-setup/lib/chroot.sh
  rm -f /mnt/root/arch-setup.env

  # Passwords travel through a pipe and are never written to disk.
  printf '%s:%s\n' "$USERNAME" "$USER_PASS" | arch-chroot /mnt chpasswd
  arch-chroot /mnt passwd --lock root

  install_bootloader
}

finish() {
  info "Done"
  install -m 600 "$LOG" /mnt/var/log/arch-setup.log || true
  if yesno "Unmount and reboot now? (remove the USB stick)"; then
    umount -R /mnt
    (( ENCRYPT )) && cryptsetup close cryptroot
    reboot
  fi
}
