ESP_SIZE_GIB=2
MIN_FREE_GIB=32

free_space_check() {
  [[ $(blkid -o value -s PTTYPE "$DISK") == gpt ]] || { bad "Free-space install needs a GPT disk."; return 1; }
  local s e ss gib
  s=$(sgdisk -F "$DISK"); e=$(sgdisk -E "$DISK"); ss=$(blockdev --getss "$DISK")
  gib=$(( (e - s + 1) * ss / 1024**3 ))
  (( gib >= MIN_FREE_GIB )) || { bad "Largest free block is ${gib} GiB, need ${MIN_FREE_GIB}. Shrink Windows from inside Windows first."; return 1; }
  printf '  %s%s%s Largest free block: %s GiB\n' "$C_OK" "$G_OK" "$C_R" "$gib"
}

part_path() { [[ $DISK =~ [0-9]$ ]] && echo "${DISK}p$1" || echo "$DISK$1"; }

next_partnum() {
  local n=1
  while sgdisk -p "$DISK" | awk '$1 ~ /^[0-9]+$/{print $1}' | grep -qx "$n"; do ((n++)); done
  echo "$n"
}

partition_disk() {
  if [[ $DISK_MODE == wipe ]]; then
    wipefs -af "$DISK"
    sgdisk --zap-all "$DISK"
    sgdisk -o "$DISK"        # fresh GPT, so the free-block queries below are clean
  fi
  local start end esp_end
  start=$(sgdisk -F "$DISK"); end=$(sgdisk -E "$DISK")

  ESP_NUM=$(next_partnum)
  sgdisk -n "$ESP_NUM:$start:+${ESP_SIZE_GIB}G" -t "$ESP_NUM:ef00" -c "$ESP_NUM:ARCH_ESP" "$DISK"
  esp_end=$(sgdisk -i "$ESP_NUM" "$DISK" | awk '/^Last sector/{print $3}')

  ROOT_NUM=$(next_partnum)
  sgdisk -n "$ROOT_NUM:$((esp_end + 1)):$end" -t "$ROOT_NUM:8300" -c "$ROOT_NUM:ARCH_ROOT" "$DISK"

  partprobe "$DISK"; udevadm settle
  ESP=$(part_path "$ESP_NUM"); ROOT_PART=$(part_path "$ROOT_NUM")
}

disk_prepare() {
  stage partition
  info "Partitioning $DISK"
  partition_disk
  wipefs -af "$ESP" "$ROOT_PART"

  ROOT_DEV=$ROOT_PART
  if (( ENCRYPT )); then
    stage encrypt
    info "Encrypting $ROOT_PART"
    printf '%s' "$LUKS_PASS" | cryptsetup luksFormat --type luks2 --batch-mode --key-file - "$ROOT_PART"
    printf '%s' "$LUKS_PASS" | cryptsetup open --key-file - "$ROOT_PART" cryptroot
    ROOT_DEV=/dev/mapper/cryptroot
  fi

  stage fs
  info "Creating filesystems"
  mkfs.fat -F32 -n ARCH_ESP "$ESP"
  mkfs.btrfs -f -L arch "$ROOT_DEV"

  mount "$ROOT_DEV" /mnt
  local sv
  for sv in @ @home @log @pkg @snapshots; do btrfs subvolume create "/mnt/$sv"; done
  umount /mnt

  local o=noatime,compress=zstd
  mount -o "$o,subvol=@" "$ROOT_DEV" /mnt
  mount --mkdir -o "$o,subvol=@home"      "$ROOT_DEV" /mnt/home
  mount --mkdir -o "$o,subvol=@log"       "$ROOT_DEV" /mnt/var/log
  mount --mkdir -o "$o,subvol=@pkg"       "$ROOT_DEV" /mnt/var/cache/pacman/pkg
  mount --mkdir -o "$o,subvol=@snapshots" "$ROOT_DEV" /mnt/.snapshots
  mount --mkdir -o fmask=0077,dmask=0077  "$ESP" /mnt/boot
}
