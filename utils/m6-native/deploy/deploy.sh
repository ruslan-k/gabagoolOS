#!/bin/sh
# Device side of a guarded triple deployment. Files are identified by content
# hash only, so no stale PID is ever signalled. The supervisor restarts by
# itself (BusyBox respawn), so a rollback must leave a stop marker; otherwise
# it could relaunch a mixed triple mid-restore.
set -eu
umask 077
here=${0%/*}
POLL=${M6_DEPLOY_POLL-2}
M6_POWER_LATCH=${M6_POWER_LATCH-/run/m6-power-request}
# The device has no coreutils `stat`; all three deployed files are 0755 root:root.
MODE=${M6_DEPLOY_MODE-0755}
NAMES="rockbox.m6 m6-gaba-launch m6-gabagool.sh"

fail() { echo "$1"; exit 1; }

hash() { sha256sum "$1" 2>/dev/null | cut -d ' ' -f1; }
matches() { [ "$(hash "$1")" = "$2" ]; }
check_all() {  # manifest: "<sha>  <path>"
    ok=1
    while read -r want path; do
        matches "${path#\*}" "$want" || ok=0
    done < "$1"
    [ "$ok" = 1 ]
}
manifest_ok() {
    [ -s "$1" ] && [ "$(wc -l < "$1")" -eq 3 ] || return 1
    for n in $NAMES; do
        [ "$(sed -n "s|.*/[^/]*$n\$|&|p" "$1" | wc -l)" -eq 1 ] || return 1
        [ -s "$here/$2/$n" ] || return 1
    done
}
backups_ok() {
    while read -r want path; do
        want=${want#\*}
        name=${path#\*}
        name=${name##*/}
        matches "$here/old/$name" "$want" || return 1
    done < "$here/old.sha256"
}
stop_player() {
    [ -e "$here/stop" ] && return 0
    : > "$here/stop"
    sync
    # The supervisor checks the stop marker before its next launch and holds,
    # so respawn cannot relaunch a mixed triple while files are renamed. Any
    # candidate player that is running loses its parent (PDEATHSIG) or exits.
    [ -n "${M6_DEPLOY_TEST-no}" ] && { echo DEPLOY_TEST_STOP; return 0; }
    pid=$(pidof libc.so 2>/dev/null || true)
    if [ -n "$pid" ]; then
        for p in $pid; do kill -TERM "$p" 2>/dev/null || true; done
        n=0
        while [ "$n" -lt 10 ] && kill -0 $pid 2>/dev/null; do sleep 1; n=$((n + 1)); done
    fi
}
restore_originals() {
    # Stage every file first: a verified copy in the target directory, then a
    # short rename window per file. A partial failure is retried on the next call.
    stop_player
    backups_ok || fail DEPLOY_RESTORE_BACKUP_BAD
    for n in $NAMES; do
        cat "$here/old/$n" > "$here/restore.$n" || fail "DEPLOY_STAGE_FAILED $n"
        chmod "$MODE" "$here/restore.$n" || fail "DEPLOY_STAGE_FAILED $n"
    done
    while read -r want path; do
        path=${path#\*}
        mv -f "$here/restore.${path##*/}" "$path" || fail "DEPLOY_RENAME_FAILED ${path##*/}"
    done < "$here/old.sha256"
    check_all "$here/old.sha256" || fail DEPLOY_RESTORE_FAILED
    rm -f "$here/stop" "$M6_POWER_LATCH"
    sync
    echo DEPLOY_RESTORED
}

arm() {
    deadline=$(($(date +%s) + $1))
    manifest_ok "$here/old.sha256" old && manifest_ok "$here/new.sha256" new ||
        fail DEPLOY_MANIFEST_BAD
    backups_ok || fail DEPLOY_BACKUP_BAD
    [ -e "$here/watchdog.pid" ] && fail DEPLOY_ALREADY_ARMED
    ( while [ "$(date +%s)" -lt "$deadline" ]; do
          if [ -e "$here/accepted" ]; then
              check_all "$here/new.sha256" && { echo DEPLOY_WATCHDOG_ACCEPTED; exit 0; }
              echo DEPLOY_WATCHDOG_ACCEPTED_HASH_MISMATCH
              restore_originals || exit 1
              exit 1
          fi
          check_all "$here/new.sha256" || {
              echo DEPLOY_WATCHDOG_MISMATCH
              restore_originals || exit 1
              exit 1
          }
          sleep "$POLL"
      done
      [ -e "$here/accepted" ] && exit 0
      echo DEPLOY_WATCHDOG_TIMEOUT
      restore_originals || exit 1 ) >>"$here/watchdog.log" 2>&1 &
    echo $! > "$here/watchdog.pid"
    echo "DEPLOY_WATCHDOG_ARMED pid=$!"
}

accept() {
    [ "$#" -eq 1 ] || fail DEPLOY_ACCEPT_NEEDS_COMMIT
    # Accepting before the candidates are live, after the deadline, or after a
    # rollback started would leave a broken triple marked as approved.
    check_all "$here/new.sha256" || fail DEPLOY_ACCEPT_HASH_MISMATCH
    [ "$(cat "$here/commit" 2>/dev/null)" = "$1" ] || fail DEPLOY_ACCEPT_COMMIT_MISMATCH
    grep -q DEPLOY_RESTORED "$here/watchdog.log" 2>/dev/null && fail DEPLOY_ACCEPT_AFTER_RESTORE
    : > "$here/accepted"
    echo DEPLOY_ACCEPTED
}

stop_watchdog() {
    [ -e "$here/watchdog.pid" ] || return 0
    pid=$(cat "$here/watchdog.pid")
    # Only signal a PID that still runs this script's watchdog subshell.
    if [ -r "/proc/$pid/cmdline" ] &&
       tr '\0' ' ' < "/proc/$pid/cmdline" | grep -q "$here/deploy.sh"; then
        kill -TERM "$pid" 2>/dev/null || true
    fi
    rm -f "$here/watchdog.pid"
}

check_only() {
    manifest_ok "$here/old.sha256" old || fail check_original_manifest=bad
    manifest_ok "$here/new.sha256" new || fail check_candidate_manifest=bad
    backups_ok || fail check_backup_hashes=bad
    check_all "$here/old.sha256" && echo check_installed=original ||
        { check_all "$here/new.sha256" && echo check_installed=candidate; }
    echo check_ok
}

status() {
    echo "accepted=$([ -e "$here/accepted" ] && echo yes || echo no)"
    echo "watchdog=$([ -e "$here/watchdog.pid" ] && cat "$here/watchdog.pid" || echo none)"
    echo "stop=$([ -e "$here/stop" ] && echo yes || echo no)"
    check_all "$here/old.sha256" && echo hashes=original || echo hashes=original-mismatch
    check_all "$here/new.sha256" && echo hashes=candidate || echo hashes=candidate-mismatch
}

case "${1-}" in
    arm) [ "$#" -eq 2 ] || exit 2; arm "$2" ;;
    accept) accept "${2-}" ;;
    restore) stop_watchdog; restore_originals ;;
    stop) stop_player; echo DEPLOY_PLAYER_STOPPED ;;
    check) check_only ;;
    status) status ;;
    *) echo "usage: $0 arm <seconds>|accept <commit>|restore|stop|check|status"; exit 2 ;;
esac
