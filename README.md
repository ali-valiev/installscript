# arch-setup, stage 1

Test in a UEFI virtual machine before real hardware. Back up anything you care about.
Disable Secure Boot. Boot the latest Arch ISO, get this folder onto it (see below), then:

    bash install.sh

The installer clears the screen for each step, shows where you are, and has a review screen
before anything is written. Esc asks whether to quit.

## 1. Get online

Ethernet works by itself. For Wi-Fi, the installer offers a numbered list of networks when it
finds no internet; or connect first by hand with `iwctl` (it is on the ISO):

    iwctl                                   # opens the iwd prompt
    [iwd]# device list                      # find the name, usually wlan0
    [iwd]# station wlan0 scan
    [iwd]# station wlan0 get-networks
    [iwd]# station wlan0 connect "Network name"     # asks for the password
    [iwd]# exit

One line instead: `iwctl --passphrase "password" station wlan0 connect "Network name"`.
If `device list` shows the adapter as "off", run `rfkill unblock wifi` and
`iwctl device wlan0 set-property Powered on`. Check with `ping -c1 archlinux.org`.
Phone hotspot: same steps, the hotspot is just a network. A hidden network needs
`station wlan0 connect-hidden "Network name"`.

## 2. Get this folder onto the ISO

- USB stick: `mount /dev/sdX1 /mnt` (then `cp -r /mnt/arch-setup ~` and `umount /mnt`).
- git: `pacman -Sy git && git clone <url> arch-setup` (needs the network from step 1).
- Test VM from this repo's setup: the project is shared read-only, so
  `mkdir -p /root/src && mount -t 9p -o trans=virtio host /root/src && cp -r /root/src ~/arch-setup`.

Then `cd ~/arch-setup && bash install.sh`.

## Layout
- install.sh        entry point and step order
- lib/              network, hardware detection, wizard, disk, system, chroot
- packages/*.txt    one package per line; edit freely
- dotfiles/         copied into ~/.config

## Keys
Layout is dwm-style master/stack; new windows go to the top of the stack.

    Super+Return  terminal (alacritty)       Super+Space   app launcher
    Super+E       files (pcmanfm)            Super+Q       close window
    Super+J/K     next/previous window       Super+Shift+Return  make window master
    Super+H/L     master narrower/wider      Super+arrows  focus by direction
    Super+1..9    workspace I..IX            Super+Shift+1..9    move window there
    Super+=/-     gaps bigger/smaller        Super+Shift+=       reset gaps
    Super+F       fullscreen                 Super+V       float this window
    Super+T       floating mode for this workspace on/off (drag to move, edges to resize)
    Super+B       hide/show bar              Super+Shift+B new random wallpaper
    Super+A       volume menu                Super+Shift+Q power menu (lock, poweroff, restart)
    Super+C       clipboard history          Super+Escape  lock
    Super+Shift+S area screenshot, opens in Satty to annotate (Enter copies)
    Super+Shift+M exit Hyprland

Closing the lid only turns the screen off; the laptop keeps running and online.
Bluetooth menu: `~/.config/hypr/scripts/btmenu.sh`. Wallpapers: `~/.config/wallpapers`.

## Virtual machines
- **virt-manager** (launcher: "Virtual Machine Manager"): QEMU/KVM through libvirt, no password needed.
  Guests use the "default" NAT network, which starts at boot. It shares whatever connection the
  host has (Wi-Fi or Ethernet), so no bridge setup is needed. UEFI and TPM are available for Windows 11 guests.
  Disks go in `/var/lib/libvirt/images` (copy-on-write off on btrfs).
- **Windows in Docker** ([dockur/windows](https://github.com/dockur/windows), launcher: "Windows" / "Stop Windows"):
  the first start downloads and installs Windows 11 (~8 GB). Login `Docker` / `admin`.
  Settings: `~/.config/windows/compose.yml`. Disk: `~/.local/share/windows`. `~/Shared` is drive Z: in Windows.
- Docker is told not to block forwarded traffic (`/etc/docker/daemon.json`), which would otherwise
  cut the libvirt guests off the network.

## Snapshots
`sudo snapper -c root list` shows them. `sudo snapper -c root undochange A..B` reverts file changes.
/boot (kernel and initramfs) is not part of snapshots, and boot-menu rollback is not set up yet.
