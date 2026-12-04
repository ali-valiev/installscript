die()   { echo "ERROR: $*" >&2; exit 1; }
info()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

ui_bootstrap() {
  info "Preparing the installer UI"
  timedatectl set-ntp true
  # Wait for the ISO's keyring setup, otherwise signature checks can fail.
  systemctl start pacman-init.service
  pacman -Sy --noconfirm --needed archlinux-keyring gum
}

header() { gum style --border rounded --padding "0 2" --bold "$1"; }
yesno()  { gum confirm "$1"; }
pick()   { local h=$1; shift; gum choose --header "$h" "$@"; }
multi()  { local h=$1 sel=$2; shift 2; gum choose --no-limit --header "$h" --selected "$sel" "$@"; }
input()  { gum input --header "$1" --value "${2:-}"; }

# new_secret VAR "label": ask twice, require a match
new_secret() {
  local -n _out=$1
  local a b
  while true; do
    a=$(gum input --password --header "$2")
    b=$(gum input --password --header "$2 (again)")
    [[ -n $a && $a == "$b" ]] && break
    gum style --foreground 1 "Empty or not matching, try again."
  done
  _out=$a
}
