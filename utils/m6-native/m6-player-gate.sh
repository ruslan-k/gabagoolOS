#!/bin/sh
# Player gate: the ONLY party that may hand the machine to the player.
#
# inittab runs /etc/m6-brain.sh (a stub that is never replaced). The brain runs
# this gate; if the gate or an installed candidate misbehaves, the brain noticed
# how much uptime it got and reprovisions the supervisor.
#
#   normal:     gate -> EXEC held for the player lifetime -> supervisor
#   deployment: deployer holds EXEC for a whole transaction -> gate yields
#
# The gate never recovers a session: a session lives in a directory the deployer
# owns and resuming it here would act on state nobody re-verified. A left-over
# session makes the gate REFUSE to start the player (`player held`); the
# operator then runs `deploy.sh recover`.
set -eu
PATH=/bin:/sbin:/usr/bin:/usr/sbin
SUP=/etc/m6-gabagool.sh
EXEC=/run/m6-player-exec.lock
DEPLOY=/run/m6-deploy.lock
SESSIONS=/run/m6-session
LOG=/data/m6-gate.log

say() { printf '%s gate: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null || true; }

# flock(1) is the platform primitive here; a mkdir fallback would reintroduce the
# stale-owner handling this gate exists to avoid.
command -v flock >/dev/null 2>&1 || { say "flock missing, refusing to start player"; exec sleep 30; }

# 1. Wait for the global deployment lock. Order is DEPLOY then EXEC so the
#    deployer (EXEC then DEPLOY) can never deadlock against the gate.
exec 8>"$DEPLOY"
if ! flock -s -n 8; then
    say "deployment in progress, yielding"
    exec 8>&-
    exec sleep 5
fi

# 2. Take exclusive player ownership for the whole player lifetime; released only
#    when the supervisor exits.
exec 9>"$EXEC"
flock -x 9

# 3. Refuse to start while any registered session is unfinished. A session with
#    no readable state is NOT clean. The locks are dropped first, otherwise the
#    operator's `recover` could never take them.
for d in "$SESSIONS"/*; do
    [ -d "$d" ] || continue
    s=$(cat "$d/state" 2>/dev/null || true)
    case $s in
        idle|RESTORED|ACCEPTED) ;;
        *) say "player held: unfinished session $d (${s:-unknown})"
           exec 9>&-
           exec 8>&-
           exec sleep 30 ;;
    esac
done

say "starting player"
exec "$SUP"
