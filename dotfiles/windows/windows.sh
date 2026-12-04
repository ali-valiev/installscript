#!/bin/sh
# Start or stop the Windows container and open its viewer.  windows.sh start|stop
compose="docker compose -f $HOME/.config/windows/compose.yml"
url=http://127.0.0.1:8006
notify() { notify-send -a Windows Windows "$1"; }

case ${1:-start} in
stop)
    pkill -f -- "--app=$url" 2>/dev/null   # close the viewer window
    notify "Shutting down…"
    if $compose stop >/dev/null 2>&1; then notify "Stopped"; else notify "Could not stop (is it running?)"; fi
    exit 0 ;;
esac

[ -e /dev/kvm ] || { notify "KVM is not available (enable virtualization in the firmware)"; exit 1; }
docker info >/dev/null 2>&1 || { notify "Docker is not reachable. Log out and back in once after install."; exit 1; }

store="$HOME/.local/share/windows"
if [ ! -d "$store" ]; then
    mkdir -p "$store"
    chattr +C "$store" 2>/dev/null   # btrfs: no copy-on-write for the disk image (much faster)
fi
mkdir -p "$HOME/Shared"

if [ -z "$(docker ps -q -f name='^windows$')" ]; then
    docker image inspect dockurr/windows >/dev/null 2>&1 || notify "First start: downloading the container image…"
    $compose up -d >/dev/null 2>&1 || { notify "Could not start the container (see: $compose logs)"; exit 1; }
    notify "Starting…"
fi

i=0
until curl -fs -o /dev/null "$url"; do
    i=$((i + 1)); [ "$i" -gt 90 ] && { notify "Viewer did not come up (see: $compose logs)"; exit 1; }
    sleep 1
done

if command -v google-chrome-stable >/dev/null; then
    exec google-chrome-stable --app="$url" --class=windows-viewer
else
    exec xdg-open "$url"
fi
