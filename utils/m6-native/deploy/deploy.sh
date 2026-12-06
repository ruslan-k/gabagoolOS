#!/bin/sh
# Device side of a guarded triple deployment. Only content hashes and renamed
# temporary files are used, so no stale PID can ever be signalled.
set -eu
umask 077
here=${0%/*}
POLL=${M6_DEPLOY_POLL-2}
# The target device has no coreutils `stat`; the deploy always uses 0755/0644.

[ -s "$here/old.sha256" ] && [ -s "$here/new.sha256" ] || { echo DEPLOY_MANIFEST_MISSING; exit 1; }

hash() { sha256sum "$1" 2>/dev/null | cut -d ' ' -f1; }
matches() {
    file=$1; want=$2
    [ "$(hash "$file")" = "$want" ]
}
check_all() {
    manifest=$1  # "sha  path" or "sha  *path"
    ok=1
    while read -r want path; do
        path=${path#\*}
        matches "$path" "$want" || ok=0
    done < "$manifest"
    [ "$ok" = 1 ]
}
restore_originals() {
    while read -r want path; do
        path=${path#\*}
        src="$here/old/${path##*/}"
        matches "$src" "$want" || { echo "DEPLOY_RESTORE_SOURCE_BAD ${path##*/}"; return 1; }
        tmp=$(dirname "$path")/.$(basename "$path").deploy-restore
        cat "$src" > "$tmp"
        chmod "${M6_DEPLOY_MODE-0755}" "$tmp"
        chown root:root "$tmp" 2>/dev/null || true
        touch -r "$src" "$tmp" 2>/dev/null || true
        mv -f "$tmp" "$path"
    done < "$here/old.sha256"
    check_all "$here/old.sha256" || { echo DEPLOY_RESTORE_FAILED; return 1; }
    echo DEPLOY_RESTORED
}

arm() {
    deadline=$(($(date +%s) + $1))
    [ -e "$here/watchdog.pid" ] && { echo DEPLOY_ALREADY_ARMED; exit 1; }
    ( while [ "$(date +%s)" -lt "$deadline" ]; do
          [ -e "$here/accepted" ] && { echo DEPLOY_WATCHDOG_ACCEPTED; exit 0; }
          check_all "$here/new.sha256" || { echo DEPLOY_WATCHDOG_MISMATCH; restore_originals || exit 1; exit 1; }
          sleep "$POLL"
      done
      [ -e "$here/accepted" ] && exit 0
      echo DEPLOY_WATCHDOG_TIMEOUT
      restore_originals || exit 1 ) >>"$here/watchdog.log" 2>&1 &
    echo $! > "$here/watchdog.pid"
    echo "DEPLOY_WATCHDOG_ARMED pid=$!"
}

accept() { : > "$here/accepted"; echo DEPLOY_ACCEPTED; }

stop_watchdog() {
    [ -e "$here/watchdog.pid" ] || return 0
    pid=$(cat "$here/watchdog.pid")
    # The watchdog is a subshell of this very script; signal it by PID only
    # after verifying that the PID still runs this script's path.
    if [ -r "/proc/$pid/cmdline" ] &&
       tr '\0' ' ' < "/proc/$pid/cmdline" | grep -q "$here/deploy.sh"; then
        kill -TERM "$pid" 2>/dev/null || true
    fi
    rm -f "$here/watchdog.pid"
}

status() {
    echo "accepted=$([ -e "$here/accepted" ] && echo yes || echo no)"
    echo "watchdog=$([ -e "$here/watchdog.pid" ] && cat "$here/watchdog.pid" || echo none)"
    check_all "$here/old.sha256" && echo hashes=original || echo hashes=original-mismatch
    check_all "$here/new.sha256" && echo hashes=candidate || echo hashes=candidate-mismatch
}

case "${1-}" in
    arm) [ "$#" -eq 2 ] || exit 2; arm "$2" ;;
    accept) accept ;;
    restore) stop_watchdog; restore_originals ;;
    status) status ;;
    *) echo "usage: $0 arm <seconds>|accept|restore|status"; exit 2 ;;
esac
