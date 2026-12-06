live_disk() {
  local src
  src=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null) || return 0
  lsblk -npo PKNAME "$src" | head -n1
}

# One line per installable disk: "/dev/vda   60G   QEMU HARDDISK   (Windows found)"
disk_choices() {
  local skip name size model note
  skip=$(live_disk)
  while read -r name size model; do
    [[ $name == "$skip" || $name == *zram* ]] && continue
    note=""
    lsblk -no FSTYPE,PARTTYPENAME "$name" 2>/dev/null | grep -qiE 'ntfs|microsoft' && note="   (Windows found)"
    printf '%s   %-8s %s%s\n' "$name" "$size" "${model:-disk}" "$note"
  done < <(lsblk -dpno NAME,SIZE,TYPE,MODEL | awk '$3 == "disk" { n = $1; s = $2; $1 = $2 = $3 = ""; sub(/^ +/, ""); print n, s, $0 }')
}

step_disk() {
  local choice mode
  while true; do
    screen 1 "Where should Arch Linux go?" "The live USB stick is not listed. Nothing is written until you confirm on the last screen."
    mapfile -t _disks < <(disk_choices)
    (( ${#_disks[@]} )) || die "No installable disk found."
    choice=$(pick "Target disk" "${_disks[@]}")
    DISK=${choice%% *}
    answered "Disk" "$DISK"
    printf '\n'; hint "What is on it now:"
    mapfile -t _layout < <(lsblk -o NAME,SIZE,FSTYPE,LABEL "$DISK")
    box "${_layout[@]}"
    printf '\n'
    mode=$(pick "How should the disk be used?" \
      "Wipe the whole disk   - erase everything and use all of it" \
      "Use free space        - keep other systems such as Windows (needs ${MIN_FREE_GIB} GiB free)")
    case $mode in
      Wipe*) DISK_MODE=wipe; break ;;
      *)     DISK_MODE=free
             if free_space_check; then break; fi
             hint "Pick another disk or mode."; sleep 3 ;;
    esac
  done
  answered "Mode" "$([[ $DISK_MODE == wipe ]] && echo 'wipe the whole disk' || echo 'use the free space')"

  ENCRYPT=0 LUKS_PASS="" AUTOLOGIN=0
  printf '\n'; hint "LUKS2 encryption protects your files if the laptop is lost. The passphrase is asked at every boot."
  if yesno "Encrypt the system?"; then
    ENCRYPT=1
    new_secret LUKS_PASS "Disk passphrase (typed with the US layout at boot)"
    answered "Encryption" "LUKS2"
  else
    answered "Encryption" "off"
  fi
}

valid_layouts() {   # every comma-separated item must be a known X11 layout
  local l all
  all=$(localectl list-x11-keymap-layouts 2>/dev/null) || return 0
  [[ -n $all ]] || return 0
  for l in ${1//,/ }; do grep -qx -- "$l" <<<"$all" || return 1; done
  [[ -n $1 ]]
}

step_system() {
  local tz
  screen 2 "Your system and account" "These are the basics of the installed system."
  HOST=$(input "Computer name (hostname)" "${HOST:-arch}")
  until [[ $HOST =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]]; do bad "Letters, digits and - only."; HOST=$(input "Computer name (hostname)" "arch"); done
  answered "Hostname" "$HOST"
  USERNAME=$(input "Username" "${USERNAME:-}")
  until [[ $USERNAME =~ ^[a-z_][a-z0-9_-]{0,30}$ && $USERNAME != root ]]; do bad "Lowercase letters, digits, _ and - only."; USERNAME=$(input "Username"); done
  answered "User" "$USERNAME"
  new_secret USER_PASS "Password for $USERNAME (also used for sudo)"
  answered "Password" "set"
  printf '\n'
  while true; do
    tz=$(timedatectl list-timezones | gum filter --header "Time zone  (type to search)" --value "${TIMEZONE:-Asia/Baku}" --height 8) && [[ -n $tz ]] && break
    quit_prompt
  done
  TIMEZONE=$tz
  answered "Time zone" "$TIMEZONE"
  printf '\n'; hint "Desktop layouts, the first is the default; Alt+Shift switches. Examples: us,az,ru,tr,de"
  KB_LAYOUTS=$(input "Keyboard layouts" "${KB_LAYOUTS:-us,az}")
  until valid_layouts "$KB_LAYOUTS"; do bad "Unknown layout in '$KB_LAYOUTS'. See: localectl list-x11-keymap-layouts"; KB_LAYOUTS=$(input "Keyboard layouts" "us,az"); done
  answered "Layouts" "$KB_LAYOUTS"
  AUTOLOGIN=0
  if (( ENCRYPT )); then
    printf '\n'; hint "The disk passphrase is already typed at boot, so a second login can be skipped."
    yesno "Log in automatically after unlocking the disk?" && AUTOLOGIN=1
    answered "Auto-login" "$([[ $AUTOLOGIN == 1 ]] && echo on || echo off)"
  fi
}

EXTRA_ITEMS=("git         version control" "btop        resource monitor" "fastfetch   system info in the terminal"
             "mpv         video player" "imv         image viewer" "zathura     PDF viewer")

step_apps() {
  local line
  screen 3 "Apps" "The desktop and the main tools are always installed. Pick the extras you want."
  box "Hyprland desktop: waybar, fuzzel, mako, hyprlock" \
      "Firefox and Google Chrome, Alacritty, PCManFM" \
      "Neovim, git tooling, clang/cmake, Python, Node, Java, bun" \
      "Docker, virt-manager (QEMU/KVM), Ansible, qBittorrent" \
      "Claude Code and opencode"
  printf '\n'
  TERMINAL=alacritty FILEMANAGER=pcmanfm
  EXTRAS=()
  while read -r line; do [[ -n $line ]] && EXTRAS+=("${line%% *}"); done < <(
    multi "Extras  (x: toggle, enter: continue)" "${EXTRA_ITEMS[0]},${EXTRA_ITEMS[1]}" "${EXTRA_ITEMS[@]}")
  answered "Extras" "${EXTRAS[*]:-none}"
  sleep 0.6
}

read_list() { grep -vE '^\s*(#|$)' "$ROOT_DIR/packages/$1.txt"; }

build_package_list() {
  mapfile -t PKGS < <(read_list base; read_list desktop; read_list apps)
  PKGS+=("${CPU_PKGS[@]}" "${GPU_PKGS[@]}")
  local p
  for p in "${EXTRAS[@]}"; do
    case $p in
      "")        ;;
      zathura)   PKGS+=(zathura zathura-pdf-mupdf tesseract-data-eng) ;;  # mupdf pulls tesseract; else the first OCR language (Afrikaans) is picked
      *)         PKGS+=("$p") ;;
    esac
  done
}

# Fails before the disk is touched. Also records how many bytes pacstrap will download (for the progress bar):
# resolved against an empty system root, so packages already on the live ISO are counted as well.
check_packages() {
  local tmp urls
  tmp=$(mktemp -d)
  mkdir -p "$tmp/var/lib/pacman"
  ln -s /var/lib/pacman/sync "$tmp/var/lib/pacman/sync"
  urls=$(pacman -r "$tmp" --dbpath "$tmp/var/lib/pacman" --cachedir /var/cache/pacman/pkg \
           -Sp --noconfirm --print-format '%s %l' "${PKGS[@]}") || { rm -rf "$tmp"; return 1; }
  rm -rf "$tmp"
  mkdir -p "$UI_DIR"
  awk '{ s += $1 } END { print s + 0 }' <<<"$urls" > "$UI_DIR/dl_total"
  awk 'END { print NR }' <<<"$urls" > "$UI_DIR/pkg_total"
  echo "${#PKGS[@]} packages requested, $(awk 'END { print NR }' <<<"$urls") with dependencies"
}

verify_packages() {
  screen 4 "Checking the package list" "Makes sure everything exists and measures the download size, before the disk is touched."
  build_package_list
  ui_run "Checking ${#PKGS[@]} packages and their sizes" check_packages \
    || die "Package check failed. Nothing on disk was changed."
}

review_table() {
  local enc=none auto="" apps="desktop + tools"
  (( ENCRYPT )) && enc="LUKS2"
  (( AUTOLOGIN )) && auto="   auto-login on"
  (( ${#EXTRAS[@]} )) && apps+=", extras: ${EXTRAS[*]}"
  printf '  %s%-12s%s %s%s%s   (%s)\n' "$C_DIM" "Disk" "$C_R" "$C_B" "$DISK" "$C_R" \
    "$([[ $DISK_MODE == wipe ]] && echo 'will be ERASED' || echo 'free space only')"
  printf '  %s%-12s%s %s\n' "$C_DIM" "Encryption" "$C_R" "$enc"
  printf '  %s%-12s%s %s@%s%s\n' "$C_DIM" "User" "$C_R" "$USERNAME" "$HOST" "$auto"
  printf '  %s%-12s%s %s     keyboard %s\n' "$C_DIM" "Time zone" "$C_R" "$TIMEZONE" "$KB_LAYOUTS"
  printf '  %s%-12s%s %s\n' "$C_DIM" "Graphics" "$C_R" "${GPUS[*]:-generic (virtual / unknown)}"
  printf '  %s%-12s%s %s\n' "$C_DIM" "Apps" "$C_R" "$apps"
}

wizard() {
  step_disk
  step_system
  step_apps
  local choice
  while true; do
    screen 4 "Review" "Check everything. Nothing has been written to the disk yet."
    review_table
    printf '\n'
    if [[ " ${GPUS[*]} " == *" nvidia "* ]]; then
      warn "nvidia-open supports Turing (GTX 16xx / RTX 20xx) and newer only."; printf '\n'
    fi
    choice=$(pick "What next?" "Install now" "Change disk and encryption" "Change system and user" "Change apps" "Quit")
    case $choice in
      "Install now")    break ;;
      "Change disk"*)   step_disk ;;
      "Change system"*) step_system ;;
      "Change apps"*)   step_apps ;;
      Quit)             ui_cursor_on; printf '\n'; exit 0 ;;
    esac
  done
}

# Last question before anything is written.
confirm_plan() {
  screen 4 "Last check" "Packages are verified. This is the point of no return."
  if [[ $DISK_MODE == wipe ]]; then
    box "EVERYTHING on $DISK will be erased:" "" "$(lsblk -dno SIZE,MODEL "$DISK" | sed 's/^ *//')"
    printf '\n'
    until [[ $(input "Type $DISK to confirm" "") == "$DISK" ]]; do bad "Not matching."; done
  else
    warn "Two new partitions will be created in the free space of $DISK. Existing systems are left alone."
    printf '\n'
    yesno "Create them and install?" || { ui_cursor_on; die "Not confirmed."; }
  fi
}
