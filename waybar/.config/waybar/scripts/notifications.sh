#!/bin/sh
# notifications.sh — waybar's notification bell and the data behind its
# history panel (control.py notifications), on top of mako.
#
#   get           waybar JSON: a bell, with the number of notifications not
#                 yet seen in the panel; class unread / dnd
#   list          JSON array for the panel: on-screen and past notifications,
#                 newest first, with the time each arrived and active:true
#                 for the ones still on screen; cleared ones are left out
#   notified ID   mako's on-notify hook: note when ID arrived, refresh waybar
#   seen          the panel was opened: everything so far counts as read
#   hide ID...    drop these from the panel     clear   drop them all
#   dnd           toggle do not disturb (mako's do-not-disturb mode)
#
# mako keeps the history itself (max-history in mako's config) but no
# arrival times and no way to clear it, so this keeps them beside it in
# $XDG_RUNTIME_DIR/notifications/. mako numbers notifications from 1 again
# when it restarts, so that state is dropped when mako's PID changes.
set -eu

dir=${XDG_RUNTIME_DIR:-/tmp}/notifications
mkdir -p "$dir"
touch "$dir/times" "$dir/hidden" "$dir/seen"

pid=$(pgrep -x -o mako || true)
if [ "$pid" != "$(cat "$dir/pid" 2>/dev/null)" ]; then
    : > "$dir/times"; : > "$dir/hidden"; : > "$dir/seen"
    printf '%s\n' "$pid" > "$dir/pid"
fi

refresh() { pkill -RTMIN+10 -x waybar 2>/dev/null || true; }

list() {
    { makoctl list -j 2>/dev/null || echo '[]'; makoctl history -j 2>/dev/null || echo '[]'; } |
        jq -s --rawfile times "$dir/times" --rawfile hidden "$dir/hidden" '
        ($times | split("\n") | map(select(length > 0) | split(" ")
            | {key: .[0], value: (.[1] | tonumber)}) | from_entries) as $t
        | ($hidden | split("\n") | map(select(length > 0))) as $h
        | (.[0] | map(. + {active: true})) + (.[1] | map(. + {active: false}))
        | unique_by(.id)
        | map(select([.id | tostring] | inside($h) | not)
              | . + {time: $t[.id | tostring]})
        | sort_by(-.id)'
}

dnd_on() { makoctl mode 2>/dev/null | grep -qx do-not-disturb; }

case ${1:-} in
get)
    seen=$(cat "$dir/seen"); seen=${seen:-0}
    unread=$(list | jq --argjson seen "$seen" 'map(select(.id > $seen)) | length')
    if dnd_on; then
        text=󰂛 class=dnd tip="Do not disturb: only urgent notifications show"
        [ "$unread" -eq 0 ] || text="󰂛  $unread"
    elif [ "$unread" -gt 0 ]; then
        text="󱅫  $unread" class=unread tip="$unread new"
    else
        text=󰂜 class=idle tip="No new notifications"
    fi
    jq -cn --arg t "$text" --arg c "$class" \
        --arg tt "$tip\nClick for history, right-click for do not disturb" \
        '{text: $t, class: $c, tooltip: ($tt | gsub("\\\\n"; "\n"))}'
    ;;
list) list ;;
notified)
    printf '%s %s\n' "${2:?id}" "$(date +%s)" >> "$dir/times"
    refresh
    ;;
seen)
    list | jq '[.[].id] | max // 0' > "$dir/seen"
    refresh
    ;;
hide)
    shift
    printf '%s\n' "$@" >> "$dir/hidden"
    refresh
    ;;
clear)
    list | jq -r '.[].id' >> "$dir/hidden"
    refresh
    ;;
dnd)
    makoctl mode -t do-not-disturb > /dev/null
    refresh
    ;;
*)
    echo "usage: ${0##*/} get|list|notified ID|seen|hide ID...|clear|dnd" >&2
    exit 2 ;;
esac
