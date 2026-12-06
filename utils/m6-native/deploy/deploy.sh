#!/bin/sh
# Device side owner of a three-file deployment transaction.
#
# One process owns every state change, so there is no cross-process race:
#   ARMED -> ACTIVE -> (timeout|mismatch) -> RESTORING -> RESTORED
#   ACTIVE -> ACCEPTED (explicit accept, hash-verified)
#   any -> RESTORE_REQUESTED -> RESTORING -> RESTORED
#
# Files are never identified by PID. The supervisor refuses to relaunch while
# the stop marker exists, so respawn cannot build a mixed triple; the marker is
# removed only after the original hashes are verified again.
set -u
umask 077
here=$(cd "${0%/*}" && pwd)
POLL=${M6_DEPLOY_POLL-2}
M6_POWER_LATCH=${M6_POWER_LATCH-/run/m6-power-request}
STOP=${M6_DEPLOY_STOP-/run/m6-deploy-stop}
MODE=${M6_DEPLOY_MODE-0755}
NAMES="rockbox.m6 m6-gaba-launch m6-gabagool.sh"
TESTMODE=0
[ "${M6_DEPLOY_TEST-0}" = 1 ] && TESTMODE=1

fail() { echo "DEPLOY_FAIL $*"; exit 1; }
st() { cat "$here/state" 2>/dev/null || echo none; }
set_st() { printf '%s\n' "$1" > "$here/state"; }
now() { date +%s; }

# busybox and GNU sha256sum both print "<digest>  <path>"; keep the digest.
hash() { sha256sum "$1" 2>/dev/null | sed 's/ .*//'; }
matches() { [ "$(hash "$1")" = "$2" ]; }

target_of() {
    case $1 in
        rockbox.m6) echo /data/local/br/opt/gabagool/rockbox.m6 ;;
        m6-gaba-launch) echo /usr/sbin/m6-gaba-launch ;;
        m6-gabagool.sh) echo /etc/m6-gabagool.sh ;;
        *) return 1 ;;
    esac
}
want_of() { grep -E "^[0-9a-f]{64}  $2\$" "$1" 2>/dev/null | sed 's/ .*//'; }

manifest_ok() {  # $1 = manifest, $2 = staged dir (old|new)
    [ -s "$1" ] || return 1
    [ "$(wc -l < "$1")" -eq 3 ] || return 1
    for n in $NAMES; do
        want=$(want_of "$1" "$n"); [ -n "$want" ] || return 1
        [ -s "$here/$2/$n" ] || return 1
        [ "$(hash "$here/$2/$n")" = "$want" ] || return 1
    done
}
# Several functions below test a directory set; the filesystem is not a child
# shell, so each digest check must be collected explicitly rather than relying
# on a `|| return` inside a subshell.
live_matches() {  # $1 = manifest: every target currently holds that digest
    ok=0
    for n in $NAMES; do
        want=$(want_of "$1" "$n")
        [ -n "$want" ] || ok=1
        matches "$(target_of "$n")" "$want" || ok=1
    done
    [ "$ok" = 0 ]
}

stop_candidates() {
    [ "$TESTMODE" = 1 ] && return 0
    # Terminating the launcher is enough: it keeps PDEATHSIG on the namespaced
    # player and turns parent death into SIGKILL. Match on cmdline, not pidof.
    pids=
    for d in /proc/[0-9]*; do
        [ "$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)" = "/usr/sbin/m6-gaba-launch --keep-card " ] &&
            pids="$pids ${d#/proc/}"
    done
    [ -n "$pids" ] || return 0
    for p in $pids; do kill -TERM "$p" 2>/dev/null || true; done
    n=0
    while [ "$n" -lt 10 ]; do
        alive=0
        for p in $pids; do kill -0 "$p" 2>/dev/null && alive=1; done
        [ "$alive" = 0 ] && return 0
        sleep 1; n=$((n + 1))
    done
    fail "candidate still running"
}

restore_originals() {
    set_st RESTORING
    : > "$STOP"
    sync
    stop_candidates
    manifest_ok "$here/old.sha256" old || fail "backup set incomplete"
    if ! live_matches "$here/old.sha256"; then
        # Stage every file next to its target and verify before the first swap,
        # so a half-written restore can never be observed.
        for n in $NAMES; do
            dst=$(target_of "$n")
            cat "$here/old/$n" > "$dst.deploy-restore" || fail "stage $n"
            chmod "$MODE" "$dst.deploy-restore"
            chown root:root "$dst.deploy-restore" 2>/dev/null || true
            touch -r "$here/old/$n" "$dst.deploy-restore" 2>/dev/null || true
            matches "$dst.deploy-restore" "$(want_of "$here/old.sha256" "$n")" ||
                fail "staged $n unverified"
        done
        for n in $NAMES; do
            dst=$(target_of "$n")
            mv -f "$dst.deploy-restore" "$dst" || fail "rename $n"
        done
        sync
    fi
    live_matches "$here/old.sha256" || fail "restored hashes differ"
    rm -f "$STOP" "$M6_POWER_LATCH"
    sync
    set_st RESTORED
    echo DEPLOY_RESTORED
}

arm() {  # $1 = seconds
    # The watchdog runs the whole transaction, so it must be armed while the
    # targets still hold the originals and before the host starts copying.
    case $(st) in
        ARMED|ACTIVE|ACCEPTED) fail "already armed or installed (state=$(st))" ;;
        RESTORING) fail "restore running" ;;
    esac
    manifest_ok "$here/old.sha256" old || fail "old manifest"
    manifest_ok "$here/new.sha256" new || fail "new manifest"
    deadline=$(( $(now) + $1 ))
    set_st ARMED
    ( while :; do
          case $(st) in
            RESTORED|FAILED|ACCEPTED) exit 0 ;;
            RESTORING) sleep "$POLL"; continue ;;
            RESTORE_REQUESTED) restore_originals || { set_st FAILED; exit 1; }; exit 0 ;;
          esac
          if [ -e "$here/accept.flag" ]; then
              if live_matches "$here/new.sha256"; then
                  set_st ACCEPTED
                  echo "DEPLOY_ACCEPTED $(cat "$here/accept.flag")"
                  exit 0
              fi
              echo "DEPLOY_ACCEPT_HASH_MISMATCH"
              restore_originals || { set_st FAILED; exit 1; }
              exit 1
          fi
          [ "$(st)" = ARMED ] && live_matches "$here/new.sha256" && set_st ACTIVE
          if [ "$(st)" = ACTIVE ] && ! live_matches "$here/new.sha256"; then
              echo "DEPLOY_MISMATCH"
              restore_originals || { set_st FAILED; exit 1; }
              exit 1
          fi
          if [ "$(now)" -ge "$deadline" ]; then
              echo "DEPLOY_TIMEOUT"
              restore_originals || { set_st FAILED; exit 1; }
              exit 1
          fi
          sleep "$POLL"
      done ) >> "$here/watchdog.log" 2>&1 &
    echo "DEPLOY_WATCHDOG_ARMED pid=$!"
}

accept() {
    [ $# -eq 1 ] || fail "accept needs a commit id"
    [ "$(st)" = ACTIVE ] || fail "not ACTIVE (state=$(st))"
    [ -e "$here/accept.flag" ] && fail "accept already requested"
    printf '%s\n' "$1" > "$here/accept.flag"
    echo "DEPLOY_ACCEPT_REQUESTED $1"
}

request_restore() {
    case $(st) in
        RESTORED|FAILED|none) restore_originals ;;
        *) set_st RESTORE_REQUESTED ;;
    esac
}

check_only() {
    manifest_ok "$here/old.sha256" old || fail "old manifest"
    manifest_ok "$here/new.sha256" new || fail "new manifest"
    live_matches "$here/old.sha256" && echo installed=original
    live_matches "$here/new.sha256" && echo installed=candidate
    echo "state=$(st)"
    echo check_ok
}

status() {
    echo "state=$(st)"
    echo "stop=$([ -e "$STOP" ] && echo yes || echo no)"
    echo "accept=$([ -e "$here/accept.flag" ] && cat "$here/accept.flag" || echo none)"
}

case "${1-}" in
    arm) [ $# -eq 2 ] || exit 2; arm "$2" ;;
    accept) shift; accept "$@" ;;
    restore) request_restore ;;
    check) check_only ;;
    status) status ;;
    *) echo "usage: $0 arm <sec>|accept <commit>|restore|check|status"; exit 2 ;;
esac
