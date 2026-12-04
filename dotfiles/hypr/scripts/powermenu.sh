#!/bin/sh
# Power menu (fuzzel in dmenu mode): lock, power off, restart.
choice=$(printf '%s\n' Lock Poweroff Restart |
    fuzzel --dmenu --only-match --minimal-lines --width 20 --prompt "power: ")
case $choice in
    Lock)     pidof hyprlock >/dev/null || hyprlock ;;
    Poweroff) systemctl poweroff ;;
    Restart)  systemctl reboot ;;
esac
