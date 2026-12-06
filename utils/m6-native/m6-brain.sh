#!/bin/sh
# Boot entry outside the deployable triple. Only the deployer may change the
# player, launcher or supervisor; a failed gate is held, never "repaired" here.
set -u
PATH=/bin:/sbin:/usr/bin:/usr/sbin
GATE=/etc/m6-player-gate.sh
SUP=/etc/m6-gabagool.sh
HOLD=/run/m6-super-hold
FAILURES=/run/m6-brain.failures
START=/run/m6-brain.start
LOG=/data/m6-gate.log

say() { printf '%s brain: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null || true; }
hold() {
    say "SUPER_HOLD $*"
    (printf '%s\n' "$*" > "$HOLD") 2>/dev/null || :
    while :; do sleep 30; done  # fail closed even if /run is not writable
}
now=$(cut -d' ' -f1 /proc/uptime); now=${now%.*}
case $now in ''|*[!0-9]*) hold 'bad uptime' ;; esac
[ -e "$HOLD" ] && hold "existing hold"
[ -x "$GATE" ] && [ -x "$SUP" ] || hold 'gate or supervisor missing'

# gate sets "supervisor <uptime>" immediately before exec. Waiting for a
# deployment stays inside gate and does not create an init respawn.
if [ -e "$START" ]; then
    marker=$(cat "$START" 2>/dev/null) || hold 'bad start marker'
    set -- $marker
    [ "$#" -eq 2 ] || hold 'bad start marker'
    phase=$1; started=$2
    case $started in ''|*[!0-9]*) hold 'bad start timestamp' ;; esac
    [ "$now" -ge "$started" ] || hold 'boot clock moved backwards'
    case $phase in
        gate) failed=1 ;;
        supervisor) [ $((now - started)) -lt 60 ] && failed=1 || failed=0 ;;
        *) hold 'bad start phase' ;;
    esac
else
    failed=0
fi

( : > "$FAILURES.tmp" ) || hold 'cannot write crash budget'
if [ -e "$FAILURES" ]; then
    entries=$(cat "$FAILURES" 2>/dev/null) || hold 'cannot read crash budget'
    for t in $entries; do
        case $t in ''|*[!0-9]*) hold 'bad crash budget' ;; esac
        [ "$now" -ge "$t" ] || hold 'crash clock moved backwards'
        if [ $((now - t)) -lt 600 ]; then
            (printf '%s\n' "$t" >> "$FAILURES.tmp") || hold 'cannot prune crash budget'
        fi
    done
fi
if [ "$failed" = 1 ]; then
    (printf '%s\n' "$now" >> "$FAILURES.tmp") || hold 'cannot record crash'
fi
mv -f "$FAILURES.tmp" "$FAILURES" || hold 'cannot commit crash budget'
count=$(wc -l < "$FAILURES") || hold 'cannot read crash budget'
[ "$count" -lt 4 ] || hold "crash loop ($count failures)"

(printf 'gate %s\n' "$now" > "$START.tmp") &&
    mv -f "$START.tmp" "$START" || hold 'cannot mark gate start'
exec "$GATE"
