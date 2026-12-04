live_disk() {
  local src
  src=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null) || return 0
  lsblk -npo PKNAME "$src" | head -n1
}

choose_disk() {
  local skip list
  skip=$(live_disk)
  list=$(lsblk -dpno NAME,SIZE,TYPE,MODEL | awk -v s="$skip" '$3=="disk" && $1!=s && $1!~/zram/')
  [[ -n $list ]] || die "No installable disk found."
  DISK=$(gum choose --header "Target disk" <<<"$list" | awk '{print $1}')
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTTYPENAME "$DISK"
  case $(pick "How to use $DISK?" "Wipe whole disk (Linux only)" "Install into free space (keep other systems)") in
    Wipe*) DISK_MODE=wipe ;;
    *)     DISK_MODE=free; free_space_check ;;
  esac
}

wizard() {
  header "1/4  Disk"
  choose_disk
  ENCRYPT=0 LUKS_PASS="" AUTOLOGIN=0
  if yesno "Encrypt the system with LUKS?"; then
    ENCRYPT=1
    new_secret LUKS_PASS "Disk passphrase (typed with US layout at boot)"
  fi

  header "2/4  System and user"
  HOST=$(input "Hostname" "arch")
  until [[ $HOST =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]]; do HOST=$(input "Invalid hostname" "arch"); done
  USERNAME=$(input "Username")
  until [[ $USERNAME =~ ^[a-z_][a-z0-9_-]{0,30}$ && $USERNAME != root ]]; do USERNAME=$(input "Invalid: lowercase letters, digits, _ -"); done
  new_secret USER_PASS "Password for $USERNAME (also used for sudo)"
  TIMEZONE=$(timedatectl list-timezones | gum filter --header "Time zone" --value "Asia/Baku")
  KB_LAYOUTS=$(input "Desktop keyboard layouts, comma separated (Alt+Shift switches)" "us,az")
  if (( ENCRYPT )) && yesno "Log in automatically after unlocking the disk?"; then AUTOLOGIN=1; fi

  header "3/4  Apps"
  # Fixed set in packages/apps.txt, plus yay, Chrome, Claude Code, nvm Node and the nvim config (lib/user-apps.sh)
  TERMINAL=alacritty FILEMANAGER=pcmanfm
  mapfile -t EXTRAS   < <(multi "Extras" "git,btop" git btop fastfetch mpv imv zathura)

  header "4/4  Hardware"
  echo "Detected graphics: ${GPUS[*]:-none/virtual}"
  if [[ " ${GPUS[*]} " == *" nvidia "* ]]; then
    gum style --foreground 3 "nvidia-open supports Turing (GTX 16xx / RTX 20xx) and newer only."
  fi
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

verify_packages() {
  info "Checking that all ${#PKGS[@]} packages exist"
  pacman -Sp "${PKGS[@]}" >/dev/null || die "Package check failed. Nothing on disk was changed."
}

confirm_plan() {
  header "Review"
  cat <<PLAN
Disk        $DISK  ($DISK_MODE)
Encryption  $( ((ENCRYPT)) && echo LUKS2 || echo none )
Host/User   $HOST / $USERNAME   autologin=$AUTOLOGIN
Time zone   $TIMEZONE      Keyboard $KB_LAYOUTS
Graphics    ${GPUS[*]:-generic}
Apps        packages/apps.txt, yay, google-chrome, claude-code  + ${EXTRAS[*]:-no extras}
PLAN
  if [[ $DISK_MODE == wipe ]]; then
    gum style --foreground 1 --bold "EVERYTHING on $DISK will be erased."
    [[ $(input "Type $DISK to confirm") == "$DISK" ]] || die "Not confirmed."
  else
    yesno "Create two new partitions in the free space of $DISK?" || die "Not confirmed."
  fi
}
