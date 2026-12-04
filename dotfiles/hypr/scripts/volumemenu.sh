#!/bin/sh
# Volume menu (fuzzel in dmenu mode). Pick a level, or type any number (0-100) and press Enter.
# Also: mute, microphone mute, output device, mixer.
sink=@DEFAULT_AUDIO_SINK@ src=@DEFAULT_AUDIO_SOURCE@
tab=$(printf '\t')

out=$(wpctl get-volume "$sink")
vol=$(echo "$out" | awk '{ printf "%d", $2 * 100 + 0.5 }')
case $out in *MUTED*) mute=Unmute state=muted ;; *) mute=Mute state="$vol%" ;; esac
case $(wpctl get-volume "$src" 2>/dev/null) in *MUTED*) mic="Mic: unmute" ;; *) mic="Mic: mute" ;; esac

default=$(pactl get-default-sink 2>/dev/null)
outputs=$(pactl list sinks 2>/dev/null | awk -F': ' -v d="$default" '
    /^\tName:/        { n = $2 }
    /^\tDescription:/ { printf "Output: %s%s\t%s\n", $2, (n == d ? " *" : ""), n }')

choice=$({ printf '%s\n' "$mute" 10% 25% 50% 75% 100% "$mic"
           [ -n "$outputs" ] && printf '%s\n' "$outputs"
           echo Mixer; } |
    fuzzel --dmenu --minimal-lines --width 40 --with-nth 1 --prompt "vol $state: ")
[ -n "$choice" ] || exit 0

case $choice in
    Mute|Unmute) wpctl set-mute "$sink" toggle ;;
    Mic:*)       wpctl set-mute "$src" toggle ;;
    Output:*)    pactl set-default-sink "${choice#*"$tab"}" ;;
    Mixer)       pavucontrol & ;;
    *)  n=${choice%%%}; n=${n%% *}
        case $n in ''|*[!0-9]*) exit 0 ;; esac
        [ "$n" -gt 100 ] && n=100
        wpctl set-mute "$sink" 0
        wpctl set-volume "$sink" "$n%" ;;
esac
