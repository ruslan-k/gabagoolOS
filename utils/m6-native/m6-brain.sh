#!/bin/sh
# Never-swapped boot stub. inittab starts THIS file; it hands over to the current
# player gate. Because it is outside every deployable set, a failed deployment
# can never leave init respawning into nothing.
#
# Recovery, in order:
#   1. gate or supervisor missing / not executable -> restore the saved
#      supervisor copy and SUPER_HOLD (start nothing until an operator accepts).
#   2. too many quick starts inside a window -> crash loop: restore the saved
#      supervisor copy and SUPER_HOLD.
# The saved copy ($SUP_SAVED) is only written after a start lived LONG seconds,
# so it can never be a broken candidate.
set -u
PATH=/bin:/sbin:/usr/bin:/usr/sbin
GATE=/etc/m6-player-gate.sh
SUP=/etc/m6-gabagool.sh
SUP_SAVED=/etc/m6-gabagool.sh.lkg
HOLD=/run/m6-super-hold
COUNTER=/run/m6-brain.starts
LONG=60          # a run this long marks the installed files as known-good
MAX_STARTS=3     # quick starts inside WINDOW before declaring a crash loop
WINDOW=600
LOG=/data/m6-gate.log

say() { printf '%s brain: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null || true; }
hold() { say "SUPER_HOLD $*"; printf 'brain %s\n' "$*" > "$HOLD" 2>/dev/null; exec sleep 30; }
restore_saved() {
    [ -x "$SUP_SAVED" ] || return 1
    cp "$SUP_SAVED" "$SUP.new" && chmod 755 "$SUP.new" && mv -f "$SUP.new" "$SUP"
}

# Refuse to start while a hold is in place; only an operator removes it.
if [ -e "$HOLD" ]; then
    say "held: $(cat "$HOLD" 2>/dev/null)"
    exec sleep 30
fi

[ -x "$GATE" ] || { restore_saved && say "restored supervisor from lkg"; hold "gate missing"; }
[ -x "$SUP" ]  || { restore_saved && say "restored supervisor from lkg"; hold "supervisor missing"; }

# How long did the previous start live? init respawning this file means the last
# run ended; quick endings count against the crash-loop budget.
now=$(cut -d' ' -f1 /proc/uptime); now=${now%.*}
last=$(cat /run/m6-brain.last 2>/dev/null || true)
: > "$COUNTER.new"
while read -r t _; do
    [ -n "${t:-}" ] && [ $(( now - t )) -lt "$WINDOW" ] && echo "$t" >> "$COUNTER.new"
done < "$COUNTER" 2>/dev/null
{ [ -n "$last" ] && [ $(( now - last )) -lt "$LONG" ] && echo "$last"; } >> "$COUNTER.new"
echo "$now" >> "$COUNTER.new"
mv -f "$COUNTER.new" "$COUNTER"
starts=$(grep -c . "$COUNTER" 2>/dev/null || echo 0)
if [ "$starts" -gt "$MAX_STARTS" ]; then
    restore_saved && say "crash loop ($starts quick starts), supervisor restored"
    hold "crash loop"
fi

printf '%s\n' "$$" > /run/m6-brain.pid
echo "$now" > /run/m6-brain.last
exec "$GATE"
