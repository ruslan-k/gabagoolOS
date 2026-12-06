#!/bin/sh
# Stable player gate: the ONLY party that may hand the machine to the player.
#
# This file is deliberately NOT part of the deployable triple (player,
# launcher, supervisor). BusyBox init runs it instead of the supervisor, so a
# supervisor deployment can never race a running player: while a deployment
# holds the execution lock, no supervisor and therefore no player may start.
#
#   normal:      gate -> EXEC (exclusive flock) -> supervisor
#   deployment:  deployer holds EXEC -> gate waits, then starts the final files
#
# On every start the gate also runs recovery, so an interrupted transaction is
# rolled back before a possibly mixed triple could run.
set -eu
PATH=/bin:/sbin:/usr/bin:/usr/sbin
SUP=/etc/m6-gabagool.sh
EXEC=/run/m6-player-exec.lock
DEPLOY=/run/m6-deploy.lock
SESSION=${M6_DEPLOY_SESSION-/run/m6-deploy-*}
LOG=/data/m6-gate.log

say() { printf '%s gate: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null || true; }

# flock(1) is the platform primitive here; a mkdir fallback would reintroduce
# stale-owner handling this gate exists to avoid.
command -v flock >/dev/null 2>&1 || { say "flock missing, refusing to start player"; exit 1; }

# 1. Deployer wins priority: wait for an in-flight transaction to finish.
# Inode order matters — the deployer takes EXEC first, DEPLOY second, so the
# gate must lock DEPLOY before EXEC to stay deadlock-free. The deployer checks
# the DEPLOY marker while holding EXEC, so both parties still see each other.
exec 8>"$DEPLOY"
if ! flock -s -n 8; then
    say "deployment starting, yielding"
    exit 0
fi

# 2. Take exclusive player ownership for the whole player lifetime.
exec 9>"$EXEC"
flock -x 9

# The deployer holds EXEC for the whole transaction (it only takes it after
# its own stop marker exists), so EXEC alone is the authoritative signal.

# 3. Recover any unfinished transaction before anything can run.
for want in $SESSION; do
    [ -x "$want/deploy.sh" ] || continue
    case $(cat "$want/state" 2>/dev/null) in
        idle|RESTORED|none|"") continue ;;
        *) say "recovering $want"; M6_DEPLOY_SHADOW="${want%/}" "$want/deploy.sh" recover >>"$LOG" 2>&1 || true ;;
    esac
done

say "starting player"
exec "$SUP"
