#!/bin/sh
# Gate for the player: wait here, without creating init respawns, until the
# deployer releases both locks and any unfinished session is recovered.
set -eu
PATH=/bin:/sbin:/usr/bin:/usr/sbin
SUP=/etc/m6-gabagool.sh
EXEC=/run/m6-player-exec.lock
DEPLOY=/run/m6-deploy.lock
SESSIONS=/run/m6-session
START=/run/m6-brain.start
LOG=/data/m6-gate.log

say() { printf '%s gate: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null || true; }
command -v flock >/dev/null 2>&1 || { say 'flock missing'; while :; do sleep 30; done; }
while :; do
    exec 8>>"$DEPLOY"
    if flock -s -n 8; then
        exec 9>>"$EXEC"
        # Both locks are nonblocking. Waiting for EXEC while holding a shared
        # DEPLOY lock would deadlock a deployer holding EXEC, needing DEPLOY.
        if flock -x -n 9; then
            clean=1
            for d in "$SESSIONS"/*; do
                [ -d "$d" ] || continue
                s=$(cat "$d/state" 2>/dev/null || true)
                case $s in
                    idle|RESTORED|ACCEPTED) ;;
                    *) clean=0; say "held: unfinished session $d (${s:-unknown})"; break ;;
                esac
            done
            if [ "$clean" = 1 ]; then
                [ -x "$SUP" ] || { say 'supervisor missing'; while :; do sleep 30; done; }
                now=$(cut -d' ' -f1 /proc/uptime); now=${now%.*}
                (printf 'supervisor %s\n' "$now" > "$START.tmp") &&
                    mv -f "$START.tmp" "$START" ||
                    { say 'cannot mark supervisor start'; while :; do sleep 30; done; }
                say 'starting supervisor'
                exec "$SUP"
            fi
        fi
        exec 9>&-
    fi
    exec 8>&-
    sleep 5
 done
