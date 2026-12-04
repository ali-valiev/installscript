#!/bin/sh
# Bluetooth menu (fuzzel in dmenu mode).
#   on/off, scan, and one line per device:
#   ● connected (select = disconnect)  ○ paired (select = connect)  + new (select = pair, trust, connect)
bt()     { timeout "${T:-5}" bluetoothctl "$@" 2>/dev/null; }
idf="${XDG_RUNTIME_DIR:-/tmp}/btmenu.notify"   # reuse one notification instead of stacking them
notify() {
    id=$(cat "$idf" 2>/dev/null); id=${id:-0}
    notify-send -p -r "$id" -a Bluetooth -t "${2:-2500}" Bluetooth "$1" > "$idf"
}
menu()   { fuzzel --dmenu --only-match --minimal-lines --width 44 --with-nth 1 --prompt "$1"; }
tab=$(printf '\t')

if ! ls /sys/class/bluetooth/hci* >/dev/null 2>&1; then
    notify "No Bluetooth adapter found"; exit 0
fi
if ! systemctl is-active -q bluetooth; then
    notify "bluetooth.service is not running"; exit 0
fi

if ! bt show | grep -q 'Powered: yes'; then
    [ "$(printf 'Turn on\n' | menu 'bluetooth off: ')" = "Turn on" ] || exit 0
    rfkill unblock bluetooth 2>/dev/null
    if bt power on | grep -q succeeded; then exec "$0"; else notify "Could not turn Bluetooth on"; fi
    exit 0
fi

connected=$(bt devices Connected | awk '{print $2}')
paired=$(bt devices Paired | awk '{print $2}')

lines=$(bt devices | while read -r _ mac name; do
    [ -n "$mac" ] || continue
    if printf '%s\n' "$connected" | grep -qx "$mac"; then
        bat=$(bt info "$mac" | sed -n 's/.*Battery Percentage:.*(\([0-9]*\)).*/  \1%/p')
        printf '1● %s%s\t%s\n' "$name" "$bat" "$mac"
    elif printf '%s\n' "$paired" | grep -qx "$mac"; then
        printf '2○ %s\t%s\n' "$name" "$mac"
    else
        printf '3+ %s\t%s\n' "$name" "$mac"
    fi
done | sort | cut -c2-)

choice=$({ [ -n "$lines" ] && printf '%s\n' "$lines"
           printf '%s\n' "Scan for devices" "Turn off"; } | menu "bluetooth: ")
[ -n "$choice" ] || exit 0

case $choice in
    "Turn off")
        bt power off >/dev/null; notify "Off" ;;
    "Scan for devices")
        notify "Scanning…" 8000
        T=9 bt --timeout 8 scan on >/dev/null
        exec "$0" ;;
    *"$tab"*)
        mac=${choice#*"$tab"} name=${choice%%"$tab"*}; name=${name#* }
        case $choice in
            ●*) bt disconnect "$mac" >/dev/null; notify "Disconnected $name" ;;
            ○*) notify "Connecting $name…" 10000
                if T=15 bt connect "$mac" | grep -q successful
                then notify "Connected $name"; else notify "Could not connect $name"; fi ;;
            +*) notify "Pairing $name…" 20000
                if T=30 bt --agent NoInputNoOutput pair "$mac" | grep -qi 'pairing successful\|already paired' &&
                   bt trust "$mac" >/dev/null &&
                   T=15 bt connect "$mac" | grep -q successful
                then notify "Connected $name"; else notify "Could not pair $name"; fi ;;
        esac ;;
esac
