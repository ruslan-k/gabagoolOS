#!/bin/sh
# Player gate; wait in one process until deployment has ended and the durable
# committed manifest proves that all three live files belong to one triple.
set -eu
PATH=/bin:/sbin:/usr/bin:/usr/sbin
SUP=/etc/m6-gabagool.sh
EXEC=/run/m6-player-exec.lock
DEPLOY=/run/m6-deploy.lock
STOP=/run/m6-deploy-stop
SESSION=/data/m6-deploy/prod
START=/run/m6-brain.start
LOG=/data/m6-gate.log

say() { (printf '%s gate: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG") 2>/dev/null || :; }
park_unlocked() {
    exec 9>&-
    exec 8>&-
    say "$*"
    while :; do sleep 30; done
}

committed_ok() {
    [ -d "$SESSION" ] && [ -s "$SESSION/state" ] &&
        [ -s "$SESSION/committed.sha256" ] || return 1
    state=$(cat "$SESSION/state" 2>/dev/null) || return 1
    case $state in RESTORED|ACCEPTED) ;; *) return 1 ;; esac
    manifest=$SESSION/committed.sha256
    [ "$(wc -l < "$manifest")" -eq 3 ] || return 1
    for name in rockbox.m6 m6-gaba-launch m6-gabagool.sh; do
        case $name in
            rockbox.m6) target=/data/local/br/opt/gabagool/rockbox.m6 ;;
            m6-gaba-launch) target=/usr/sbin/m6-gaba-launch ;;
            m6-gabagool.sh) target=$SUP ;;
        esac
        line=$(grep -E "^[0-9a-f]{64}  $name\$" "$manifest" 2>/dev/null) || return 1
        [ -f "$target" ] && [ -x "$target" ] || return 1
        want=${line%% *}
        raw=$(sha256sum "$target" 2>/dev/null) || return 1
        got=${raw%% *}
        [ "$want" = "$got" ] || return 1
    done
}

command -v flock >/dev/null 2>&1 || { say 'flock missing'; while :; do sleep 30; done; }
while :; do
    if [ -e "$STOP" ]; then
        say 'stop requested; not starting a player'
        sleep 5
        continue
    fi
    exec 8>>"$DEPLOY"
    if flock -s -n 8; then
        exec 9>>"$EXEC"
        # Never block on EXEC while holding shared DEPLOY: a deployer may hold
        # EXEC and need exclusive DEPLOY, which would deadlock both parties.
        if flock -x -n 9; then
            if [ -e "$STOP" ]; then
                say 'stop requested while acquiring locks'
                exec 9>&-
                exec 8>&-
                sleep 5
                continue
            fi
            if committed_ok; then
                now=$(cut -d' ' -f1 /proc/uptime); now=${now%.*}
                (printf 'supervisor %s\n' "$now" > "$START.tmp") &&
                    mv -f "$START.tmp" "$START" || park_unlocked 'cannot mark supervisor start'
                say 'starting supervisor'
                exec "$SUP"
            fi
            say 'held: no matching committed triple'
        fi
        exec 9>&-
    fi
    exec 8>&-
    sleep 5
 done
