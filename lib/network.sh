WIFI_SSID="" WIFI_PASS=""

online() { curl -fsS --max-time 8 -o /dev/null https://archlinux.org; }

wifi_connect() {
  local dev
  dev=$(iw dev | awk '$1=="Interface"{print $2; exit}')
  [[ -n $dev ]] || die "No Wi-Fi device found. Plug in ethernet and retry."
  rfkill unblock wifi
  iwctl station "$dev" scan || true
  sleep 3
  iwctl station "$dev" get-networks
  read -rp "Network name (SSID): " WIFI_SSID
  read -rsp "Wi-Fi password: " WIFI_PASS; echo
  iwctl --passphrase "$WIFI_PASS" station "$dev" connect "$WIFI_SSID"
}

network_setup() {
  echo "Checking network..."
  until online; do
    echo "Offline. Setting up Wi-Fi (Ctrl+C to quit)."
    wifi_connect || echo "Connection failed."
    sleep 5
  done
  echo "Online."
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
    printf '[connection]\nid=installer-wifi\ntype=wifi\n\n[wifi]\nssid=%s\n\n[wifi-security]\nkey-mgmt=wpa-psk\npsk=%s\n' \
      "${WIFI_SSID//\\/\\\\}" "${WIFI_PASS//\\/\\\\}" > "$f" )
}
