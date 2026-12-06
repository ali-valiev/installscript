#!/usr/bin/env bash
# Stage 1: run from the official Arch ISO, booted in UEFI mode.
set -Eeuo pipefail
export LC_ALL=C.UTF-8 LANG=C.UTF-8   # box and progress glyphs; the live ISO has no locale set

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG=/tmp/arch-setup.log

source "$ROOT_DIR/lib/ui.sh"
source "$ROOT_DIR/lib/network.sh"
source "$ROOT_DIR/lib/hardware.sh"
source "$ROOT_DIR/lib/wizard.sh"
source "$ROOT_DIR/lib/disk.sh"
source "$ROOT_DIR/lib/system.sh"

trap 'ui_failed $? $LINENO "$BASH_COMMAND"' ERR
trap ui_interrupted INT
trap ui_cursor_on EXIT

preflight() {
  [[ $EUID -eq 0 ]] || die "Run as root."
  [[ -d /run/archiso ]] || die "Run this from the Arch ISO only."
  [[ -d /sys/firmware/efi ]] || die "Not booted in UEFI mode."
  mountpoint -q /mnt && die "/mnt is already mounted. Reboot the ISO and retry."
  return 0
}

main() {
  preflight
  : > "$LOG"
  network_setup          # plain prompts: gum is not available yet
  ui_bootstrap           # installs gum
  detect_hardware
  wizard                 # every question is asked here
  verify_packages        # fails BEFORE the disk is touched
  confirm_plan

  ui_live_start          # from here the screen is the progress view; output goes to the log
  disk_prepare
  system_install
  system_configure
  finish
}

main "$@"
