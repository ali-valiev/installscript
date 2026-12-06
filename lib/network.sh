WIFI_SSID="" WIFI_PASS=""

online() { curl -fsS --max-time 8 -o /dev/null https://archlinux.org; }

# Numbered menu for use before gum exists. Sets MENU_N (1-based).
menu_plain() {
  local i=1 o n
  for o in "$@"; do printf '    %s%d%s  %s\n' "$C_ACC" "$i" "$C_R" "$o"; i=$((i + 1)); done
  printf '\n'
  while true; do
    read -rp "  Choose 1-$#: " n
    if [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= $# )); then MENU_N=$n; return 0; fi
  done
}

# "name<TAB>security<TAB>signal" per visible network
wifi_list() {
  iwctl station "$1" get-networks 2>/dev/null | sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g' \
    | grep -E '[[:space:]](psk|open|8021x|wep)[[:space:]]' \
    | sed -E 's/^[ >]+//; s/[[:space:]]+(psk|open|8021x|wep)[[:space:]]+(\**).*$/\t\1\t\2/'
}

wifi_connect() {
  local dev nets=() opts=() name sec sig
  dev=$(iw dev | awk '$1=="Interface"{print $2; exit}')
  if [[ -z $dev ]]; then bad "No Wi-Fi device found. Plug in an ethernet cable."; return 1; fi
  rfkill unblock wifi
  ui_run "Scanning for Wi-Fi networks" bash -c "iwctl station $dev scan; sleep 4" || true
  while IFS=$'\t' read -r name sec sig; do
    nets+=("$name"); opts+=("$(printf '%-32s %-5s %s' "$name" "$sec" "$sig")")
  done < <(wifi_list "$dev")
  printf '\n'
  (( ${#nets[@]} )) || hint "No networks found."
  menu_plain "${opts[@]}" "Type the name by hand (hidden network)" "Scan again"
  if (( MENU_N == ${#nets[@]} + 2 )); then return 1; fi
  if (( MENU_N == ${#nets[@]} + 1 )); then read -rp "  Network name (SSID): " WIFI_SSID
  else WIFI_SSID=${nets[MENU_N - 1]}; fi
  WIFI_PASS=""
  read -rsp "  Password for $WIFI_SSID (empty = open network): " WIFI_PASS; printf '\n'
  if [[ -n $WIFI_PASS ]]; then
    ui_run "Connecting to $WIFI_SSID" iwctl --passphrase "$WIFI_PASS" station "$dev" connect "$WIFI_SSID"
  else
    ui_run "Connecting to $WIFI_SSID" iwctl station "$dev" connect "$WIFI_SSID"
  fi
}

network_setup() {
  screen 0 "Network" "The installer downloads everything it installs, so it needs internet."
  until ui_run "Checking the internet connection" online; do
    printf '\n'; bad "Offline."; printf '\n'
    menu_plain "Connect to Wi-Fi" "Try again (for example after plugging in a cable)" "Quit"
    case $MENU_N in
      1) printf '\n'; wifi_connect || true; sleep 2 ;;
      2) ;;
      3) exit 0 ;;
    esac
    screen 0 "Network" "The installer downloads everything it installs, so it needs internet."
  done
  sleep 0.5
}

# Pick fast, reachable mirrors. reflector's own "--sort rate" downloads the
# ~9 MB extra.db with a 5 s timeout; on a slower link every rating fails and the
# list keeps an arbitrary order with unreachable mirrors on top, which makes
# pacstrap fail. So reflector only proposes candidates (by archlinux.org's
# score, no downloads) and we time the small core.db from each, in parallel
# (15 s cap, so a slow or busy link still gets a ranking).
rank_mirrors() {
  local cand ranked url
  cand=$(reflector --protocol https --age 12 --latest 30 --sort score 2>/dev/null | sed -n 's/^Server = //p') || true
  ranked=$(
    for url in $cand; do
      ( t=$(curl -fso /dev/null --connect-timeout 3 --max-time 15 -w '%{time_total}' \
              "${url%%\$repo*}core/os/x86_64/core.db") && echo "$t $url" ) &
    done
    wait
  )
  ranked=$(sort -n <<<"$ranked" | head -n 10 | awk 'NF == 2 {print "Server = " $2}')
  if [[ -n $ranked ]]; then
    printf '# Ranked by arch-setup: time to fetch core.db\n%s\n' "$ranked" > /etc/pacman.d/mirrorlist
    echo "Using $(grep -c '^Server' /etc/pacman.d/mirrorlist) mirrors, fastest: $(sed -n 's/^Server = //p' /etc/pacman.d/mirrorlist | head -n1)"
  else
    echo "Mirror ranking failed, keeping the current mirrorlist"
  fi
}

# Carry the Wi-Fi entered above into the installed system.
network_persist() {
  [[ -n $WIFI_SSID ]] || return 0
  local f=/mnt/etc/NetworkManager/system-connections/installer-wifi.nmconnection
  install -d -m 755 "$(dirname "$f")"
  ( umask 077
    printf '[connection]\nid=installer-wifi\ntype=wifi\n\n[wifi]\nssid=%s\n' "${WIFI_SSID//\\/\\\\}" > "$f"
    [[ -n $WIFI_PASS ]] && printf '\n[wifi-security]\nkey-mgmt=wpa-psk\npsk=%s\n' "${WIFI_PASS//\\/\\\\}" >> "$f" || true )
}
