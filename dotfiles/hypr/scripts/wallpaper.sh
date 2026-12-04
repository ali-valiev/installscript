#!/bin/sh
# Set a random wallpaper from ~/.config/wallpapers (a different one than last time).
# No pictures there: plain background colour.
dir="${XDG_CONFIG_HOME:-$HOME/.config}/wallpapers"
last="${XDG_RUNTIME_DIR:-/tmp}/wallpaper.last"

pics=$(find "$dir" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \) 2>/dev/null)
prev=$(cat "$last" 2>/dev/null)
pick=$(printf '%s\n' "$pics" | grep -vxF -- "$prev" | shuf -n1)
[ -n "$pick" ] || pick=$(printf '%s\n' "$pics" | shuf -n1)

old=$(pgrep -x swaybg)
if [ -n "$pick" ]; then
    printf '%s\n' "$pick" > "$last"
    swaybg -m fill -i "$pick" >/dev/null 2>&1 &
else
    swaybg -c '#1d2021' >/dev/null 2>&1 &
fi
sleep 0.5                        # let the new one draw before the old one goes
# shellcheck disable=SC2086  # may be several pids
[ -n "$old" ] && kill $old 2>/dev/null
exit 0
