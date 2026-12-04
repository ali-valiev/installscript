#!/usr/bin/env bash
# Stage 1: run from the official Arch ISO, booted in UEFI mode.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG=/tmp/arch-setup.log

source "$ROOT_DIR/lib/ui.sh"
source "$ROOT_DIR/lib/network.sh"
source "$ROOT_DIR/lib/hardware.sh"
source "$ROOT_DIR/lib/wizard.sh"
source "$ROOT_DIR/lib/disk.sh"
source "$ROOT_DIR/lib/system.sh"

trap 'echo "FAILED at ${BASH_SOURCE[0]}:$LINENO: $BASH_COMMAND (log: $LOG)" >&2' ERR

preflight() {
  [[ $EUID -eq 0 ]] || die "Run as root."
  [[ -d /run/archiso ]] || die "Run this from the Arch ISO only."
  [[ -d /sys/firmware/efi ]] || die "Not booted in UEFI mode."
  mountpoint -q /mnt && die "/mnt is already mounted. Reboot the ISO and retry."
  return 0
}

main() {
  preflight
  network_setup          # plain prompts: gum is not available yet
  ui_bootstrap
  detect_hardware
  wizard                 # every question is asked here
  build_package_list
  verify_packages        # fails BEFORE the disk is touched
  confirm_plan

  exec 3>&1 4>&2
  exec > >(tee -a "$LOG") 2>&1
  disk_prepare
  system_install
  system_configure
  exec >&3 2>&4       # gum needs the real terminal again
  finish
}

main "$@"
