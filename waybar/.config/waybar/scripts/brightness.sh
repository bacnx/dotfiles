#!/bin/sh
# brightness.sh up|down|set N|get — screen brightness for keys, the waybar
# module and its panel (control.py).
#
# A laptop panel (/sys/class/backlight) goes through brightnessctl. External
# monitors go over DDC/CI (the HDMI/DP cable) through ddcutil: every monitor
# that answers, all moved together. ddcutil needs the i2c-dev module and the
# user's access to /dev/i2c-* (its udev rule grants the logged-in user).
#
#   up | down   change by $BRIGHTNESS_STEP percent (default 5) and refresh
#               waybar (signal 9)
#   set N       set to N percent (the waybar panel's slider) and refresh
#               waybar, unless BRIGHTNESS_REFRESH=0
#   get         print waybar JSON: {"text", "percentage", "tooltip"}; the text
#               carries a sun icon that grows with the brightness
#
# Finding the monitors takes about a second, so their I2C buses are cached in
# $XDG_RUNTIME_DIR for the session and found again when a write fails
# (monitor replugged, bus renumbered).
set -eu

step=${BRIGHTNESS_STEP:-5}
run=${XDG_RUNTIME_DIR:-/tmp}
cache=$run/brightness-ddc-buses

backlight() { ls /sys/class/backlight 2>/dev/null | grep -q .; }

buses() {
    [ -s "$cache" ] ||
        ddcutil detect --terse 2>/dev/null |
        sed -n 's|.*I2C bus:.*/dev/i2c-\([0-9]*\)|\1|p' > "$cache"
    cat "$cache"
}

# ddcutil --terse getvcp 10 prints "VCP 10 C <current> <max>".
ddc_get() {
    ddcutil --bus "$1" --terse getvcp 10 2>/dev/null |
        awk '$1 == "VCP" { printf "%d\n", $4 * 100 / $5 }'
}

ddc_set() {
    for bus in $(buses); do
        ddcutil --bus "$bus" --noverify setvcp 10 "$1" 2>/dev/null || return 1
    done
}

ddc_change() {    # sign: + or -
    for bus in $(buses); do
        ddcutil --bus "$bus" --noverify setvcp 10 "$1" "$step" 2>/dev/null || return 1
    done
}

case ${1:-} in
up | down)
    sign=+; [ "$1" = up ] || sign=-
    if backlight; then
        brightnessctl -q -e4 -n2 set "$step%$sign"
    else
        # A held key starts this many times a second: let one run at a time
        # and drop the presses that arrive while the monitor is busy.
        exec 9> "$run/brightness.lock"
        flock -n 9 || exit 0
        ddc_change "$sign" || { rm -f "$cache"; ddc_change "$sign"; }
    fi
    pkill -RTMIN+9 -x waybar 2>/dev/null || true
    ;;
set)
    pct=${2:-}
    case $pct in '' | *[!0-9]*) echo "usage: ${0##*/} set PERCENT" >&2; exit 2 ;; esac
    [ "$pct" -le 100 ] || pct=100
    if backlight; then
        brightnessctl -q set "$pct%"
    else
        # Wait for a write or read in progress: the panel sends only the
        # newest value, so none of these pile up.
        exec 9> "$run/brightness.lock"
        flock 9
        ddc_set "$pct" || { rm -f "$cache"; ddc_set "$pct"; }
    fi
    [ "${BRIGHTNESS_REFRESH:-1}" = 0 ] || pkill -RTMIN+9 -x waybar 2>/dev/null || true
    ;;
get)
    if backlight; then
        pct=$(brightnessctl -m | cut -d, -f4 | tr -d %)
        where="Screen (backlight)"
    else
        # Not while a write is on the bus: a read then can fail and hide
        # the module.
        exec 9> "$run/brightness.lock"
        flock 9
        bus=$(buses | head -n1)
        [ -n "$bus" ] || { echo '{"text": ""}'; exit 0; }   # no DDC monitor: hide
        pct=$(ddc_get "$bus")
        [ -n "$pct" ] || { rm -f "$cache"; echo '{"text": ""}'; exit 0; }
        where="Monitor over DDC/CI"
    fi
    if [ "$pct" -lt 34 ]; then icon=󰃞; elif [ "$pct" -lt 67 ]; then icon=󰃟; else icon=󰃠; fi
    printf '{"text": "%s  %s%%", "percentage": %s, "tooltip": "%s: %s%%\\nScroll to change"}\n' \
        "$icon" "$pct" "$pct" "$where" "$pct"
    ;;
*)
    echo "usage: ${0##*/} up|down|set N|get" >&2; exit 2 ;;
esac
