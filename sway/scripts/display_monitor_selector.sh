#!/usr/bin/env bash
# ~/.config/sway/scripts/display.sh
set -euo pipefail

# Settings
readonly WIDTH=1920
readonly HEIGHT=1080
readonly HZ_AC=144
readonly HZ_BATTERY=60

# Plain notify-send, but never abort the script if the notification daemon
# (swaync) isn't running yet, e.g. during early login.
notify() { notify-send "$1" ${2:+"$2"} || true; }

# Active outputs only (disabled outputs have .active == false)
mapfile -t OUTPUTS < <(swaymsg -t get_outputs -r | jq -r '.[] | select(.active) | .name')
COUNT=${#OUTPUTS[@]}

# Notify the current active displays and their modes, one per line
notify_displays() {
    local info
    info=$(swaymsg -t get_outputs -r | jq -r '
        .[] | select(.active)
        | "\(.name): \(.current_mode.width)x\(.current_mode.height)@\(.current_mode.refresh / 1000)Hz at \(.rect.x),\(.rect.y)"')
    notify "Active displays ($COUNT)" "$info"
}

# Returns 0 (true) when on AC power, 1 (false) when running on battery.
# "On battery" means any BAT* reports "Discharging"; every other status
# (Charging, Full, Not charging, Unknown) counts as plugged in.
is_charging() {
    local bat
    for bat in /sys/class/power_supply/BAT*; do
        [[ -r $bat/status ]] || continue
        [[ $(<"$bat/status") == "Discharging" ]] && return 1
    done
    return 0
}

# Name of the first active internal panel (eDP-*, LVDS-*, DSI-*), empty if none
internal_output() {
    swaymsg -t get_outputs -r | jq -r '
        [.[] | select(.active and (.name | test("^(eDP|LVDS|DSI)-")))]
        | first.name // empty'
}

# Prints the mode of output <name> at <w>x<h> whose refresh rate is closest
# to <hz>, formatted for `swaymsg output ... mode` (e.g. 1920x1080@60.004Hz).
# Prints nothing if the output has no mode at that resolution.
# Usage: pick_mode eDP-1 1920 1080 60
pick_mode() {
    local name=$1 w=$2 h=$3 hz=$4
    swaymsg -t get_outputs -r | jq -r \
        --arg n "$name" --argjson w "$w" --argjson h "$h" --argjson hz "$hz" '
        .[] | select(.name == $n) | .modes
        | map(select(.width == $w and .height == $h))
        | sort_by((.refresh - ($hz * 1000)) | fabs)
        | first // empty
        | "\(.width)x\(.height)@\(.refresh / 1000)Hz"'
}

case "$COUNT" in
    1)
        name=${OUTPUTS[0]}
        internal=$(internal_output)

        if [[ $name != "$internal" ]]; then
            # External monitor only: leave its mode alone
            notify_displays
            exit 0
        fi

        # Check the current status of battery
        if is_charging; then target_hz=$HZ_AC; else target_hz=$HZ_BATTERY; fi
        mode=$(pick_mode "$name" "$WIDTH" "$HEIGHT" "$target_hz")
        if [[ -n $mode ]]; then
            if swaymsg output "$name" mode "$mode" >/dev/null; then
                notify_displays
            else
                notify "$name: failed to set mode $mode"
            fi
        else
            notify "$name: no ${WIDTH}x${HEIGHT} mode available"
        fi
        ;;
    2)
        notify_displays
        # swaymsg output <name> mode 1920x1080@143.981Hz pos 0 0
        ;;
    *)
        notify "Unhandled display count: $COUNT (${OUTPUTS[*]})"
        ;;
esac
