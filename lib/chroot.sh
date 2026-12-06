#!/usr/bin/env bash
# Runs inside the new system through arch-chroot.
set -Eeuo pipefail
source /root/arch-setup.env
SRC=/opt/arch-setup

# Locale, time, host
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
echo "$HOST" > /etc/hostname

# User
useradd -m -G wheel -s /bin/bash "$USERNAME"
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel

# pacman niceties
sed -i 's/^#Color/Color/; s/^#ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf

# Compressed swap in RAM
cat > /etc/systemd/zram-generator.conf <<'CONF'
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
CONF

# Snapshots: snap-pac takes one before and after every pacman transaction
cp /usr/share/snapper/config-templates/default /etc/snapper/configs/root
sed -i 's/^TIMELINE_CREATE=.*/TIMELINE_CREATE="no"/; s/^NUMBER_LIMIT=.*/NUMBER_LIMIT="20"/' /etc/snapper/configs/root
sed -i 's/^SNAPPER_CONFIGS=.*/SNAPPER_CONFIGS="root"/' /etc/conf.d/snapper
chmod 750 /.snapshots

# Login manager
SESSION='tuigreet --time --remember --cmd start-hyprland'
cat > /etc/greetd/config.toml <<CONF
[terminal]
vt = 1

[default_session]
command = "$SESSION"
user = "greeter"
CONF
if (( AUTOLOGIN )); then
  cat >> /etc/greetd/config.toml <<CONF

[initial_session]
command = "start-hyprland"
user = "$USERNAME"
CONF
fi
install -d -o greeter -g greeter /var/cache/tuigreet

# Dotfiles
HOME_DIR=/home/$USERNAME
install -d "$HOME_DIR/.config"
cp -r "$SRC/dotfiles/." "$HOME_DIR/.config/"
{
  echo "return {"
  echo "  terminal    = \"$TERMINAL\","
  echo "  fileManager = \"$FILEMANAGER\","
  echo "  kbLayouts   = \"${KB_LAYOUTS//[^a-zA-Z0-9,_-]/}\","
  echo "  nvidiaOnly  = $( ((NVIDIA_ONLY)) && echo true || echo false ),"
  echo "}"
} > "$HOME_DIR/.config/hypr/machine.lua"
sed -i "s/^terminal=.*/terminal=$TERMINAL -e/" "$HOME_DIR/.config/fuzzel/fuzzel.ini"
cp -r "$SRC" "$HOME_DIR/arch-setup"
chown -R "$USERNAME:$USERNAME" "$HOME_DIR"

echo "##STAGE apps"
# Per-user apps: nvim config, Node via nvm, Claude Code, yay, Google Chrome (via yay). Needs network;
# a failure here is reported but does not stop the install.
bash "$SRC/lib/user-apps.sh" "$USERNAME" || true
rm -f /etc/sudoers.d/99-arch-setup-tmp   # user-apps removes it too; make sure

# Lid closed: keep running and online (no suspend); Hyprland turns the screen off
install -d /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/10-lid-keep-running.conf <<'CONF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
IdleAction=ignore
CONF

# Services
systemctl enable NetworkManager greetd fstrim.timer systemd-timesyncd snapper-cleanup.timer
# Bluetooth: adapter on at boot, faster reconnects; headset buttons control media players
sed -i -e 's/^#\?FastConnectable *=.*/FastConnectable = true/' \
       -e 's/^#\?AutoEnable *=.*/AutoEnable = true/' /etc/bluetooth/main.conf
systemctl enable bluetooth
systemctl --global enable mpris-proxy.service
# Virtual machines (virt-manager): default NAT network on at boot, so guests have internet over
# Wi-Fi or Ethernet; the user manages VMs without a password (libvirt group).
ln -sf ../default.xml /etc/libvirt/qemu/networks/autostart/default.xml
chattr +C /var/lib/libvirt/images 2>/dev/null || true   # btrfs: no copy-on-write for VM disks
systemctl enable libvirtd.service
usermod -aG libvirt,kvm "$USERNAME"
# Docker would set the firewall FORWARD policy to DROP, which cuts VM guests off the network
install -d /etc/docker
printf '{\n  "ip-forward-no-drop": true\n}\n' > /etc/docker/daemon.json

systemctl enable docker.socket
usermod -aG docker "$USERNAME"   # docker without sudo (the docker group is root-equivalent)
