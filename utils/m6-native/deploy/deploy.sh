#!/bin/sh
# Device side owner of a three-file deployment transaction.
#
# Everything that touches production runs inside this one script; the host only
# stages candidates into $here/new and drops request files (a request is a file,
# never a signal, so a stale PID can never be acted on).
#
#   idle --start--> INSTALLING --> ARMED --accept--> ACCEPTED
#                        |            |
#                        +--timeout / mismatch / restore--> RESTORING -> RESTORED
#
# While a transaction is live the supervisor sees $STOP and holds, so respawn
# cannot relaunch a mixed triple. $STOP is cleared only after the three original
# digests are verified again.
#
# Shell rule: helpers use `[ x ] || return 1` and are called directly (never
# inside $(...)), so the caller actually sees the status.
set -u
umask 077
here=$(cd "$(dirname "$0")" && pwd)
POLL=${M6_DEPLOY_POLL-1}
POWER_LATCH=${M6_POWER_LATCH-/run/m6-power-request}
STOP=${M6_DEPLOY_STOP-/run/m6-deploy-stop}
MODE=${M6_DEPLOY_MODE-0755}

# Every mutating command must be able to say exactly which tree it may touch.
#   test  : M6_DEPLOY_TEST=1 + M6_DEPLOY_ROOT, targets under that root
#   shadow: M6_DEPLOY_SHADOW=<dir>, ALL paths (targets, markers, lock) inside it
#   prod  : neither, targets under /
# A shadow drill can never reach production because nothing outside the shadow
# directory is ever named.

TOPMODE=prod
TESTMODE=0
SHADOW=
EXEC_LOCK=${M6_DEPLOY_EXEC_LOCK-}
if [ -n "${M6_DEPLOY_SHADOW-}" ]; then
    SHADOW=$(cd "$M6_DEPLOY_SHADOW" 2>/dev/null && pwd -P) ||
        { echo "DEPLOY_FAIL shadow dir missing"; exit 1; }
    [ "$SHADOW" = "$(cd "$M6_DEPLOY_SHADOW" && pwd -P)" ] || { echo "DEPLOY_FAIL shadow resolves oddly"; exit 1; }
    # Tests exercise the same checks against a temporary directory.
    case ${M6_DEPLOY_SHADOW_ALLOW-} in
        "") # /data and the mounted microSD are user storage; /run and / are not
            case $SHADOW in
                /data/*|/run/m6-sd/*) ;;
                *) echo "DEPLOY_FAIL shadow must live under /data or /run/m6-sd"; exit 1 ;;
            esac ;;
        "$SHADOW") ;;
        *) echo "DEPLOY_FAIL shadow allow-list mismatch"; exit 1 ;;
    esac
    [ -d "$SHADOW/new" ] && [ -d "$SHADOW/old" ] || { echo "DEPLOY_FAIL shadow needs old/ and new/"; exit 1; }
    ROOT=$SHADOW/root
    mkdir -p "$ROOT" || exit 1
    # Durable state lives in exactly one directory, so a reboot leaves a session
    # that recovery can still finish.
    here=$SHADOW/session
    mkdir -p "$here" || exit 1
    for d in old new; do
        [ -d "$SHADOW/$d" ] && [ ! -d "$here/$d" ] && cp -a "$SHADOW/$d" "$here/$d"
        [ -d "$here/$d" ] || { echo "DEPLOY_FAIL shadow needs old/ and new/"; exit 1; }
    done
    for m in old.sha256 new.sha256; do
        [ -s "$here/$m" ] || cp -a "$SHADOW/$m" "$here/$m" 2>/dev/null
        [ -s "$here/$m" ] || { echo "DEPLOY_FAIL shadow needs $m"; exit 1; }
    done
    TOPMODE=shadow
    LOCK=$SHADOW/lock
    POWER_LATCH=$SHADOW/power-request
    STOP=$SHADOW/deploy-stop
    [ -n "$EXEC_LOCK" ] || EXEC_LOCK=$SHADOW/player-exec.lock
elif [ "${M6_DEPLOY_TEST-0}" = 1 ]; then
    [ -n "${M6_DEPLOY_ROOT-}" ] || { echo "DEPLOY_FAIL test mode needs M6_DEPLOY_ROOT"; exit 1; }
    ROOT=$M6_DEPLOY_ROOT
    TESTMODE=1
    here=${M6_DEPLOY_STATE_DIR:-$here}
    TOPMODE=test
else
    ROOT=
fi

NAMES="rockbox.m6 m6-gaba-launch m6-gabagool.sh"
LOCK=$here/lock
CLEAR_POWER=${M6_DEPLOY_CLEAR_POWER-0}
ROLLBACK_ONLY=${M6_DEPLOY_ROLLBACK_ONLY-0}
DEBUG_STDERR=${M6_DEPLOY_DEBUG_STDERR-0}
# The player gate holds this for the whole player lifetime; a deployment may
# only run while it can take it, so no supervisor can start mid-swap.
FLOCK=${M6_DEPLOY_FLOCK-flock}

fail() { echo "DEPLOY_FAIL $*"; exit 1; }
st() { cat "$here/state" 2>/dev/null || echo idle; }
set_st() { printf '%s\n' "$1" > "$here/state.tmp" && mv -f "$here/state.tmp" "$here/state"; }
make_stop() { : > "$STOP" && [ -e "$STOP" ] || { echo DEPLOY_STOP_FAILED; return 1; }; sync; return 0; }
take_lock() { mkdir "$LOCK" 2>/dev/null || { echo "DEPLOY_BUSY owner=$(cat "$LOCK/pid" 2>/dev/null)"; return 1; }; echo $$ > "$LOCK/pid"; }
release_lock() {
    # The execution lock is released by dropping the fd, never by deleting the
    # file: a deleted lock file would let two owners hold different inodes.
    [ -n "${exec_fd_open-}" ] && eval "exec ${exec_fd_open}>&-"
    exec_fd_open=
    rm -rf "$LOCK"
}
take_exec() {  # must be the last thing before a rename; gate holds it in normal run
    [ -n "$EXEC_LOCK" ] || { echo DEPLOY_EXEC_LOCK_UNSET; return 1; }
    # fd 7 is inherited by the watchdog subshell and closed by every command
    # subprocess (POSIX: $() drops fds > 9, so we use 7 and rely on CLOEXEC-free
    # ash semantics only for the shell itself).
    exec 7>>"$EXEC_LOCK" || { echo DEPLOY_EXEC_LOCK_FAILED; return 1; }
    exec_fd_open=7
    command -v "${FLOCK%% *}" >/dev/null 2>&1 || { echo DEPLOY_FLOCK_MISSING; return 1; }
    $FLOCK -n -x 7 || { echo DEPLOY_PLAYER_RUNNING; return 1; }
    return 0
}
abandon() {  # $1 = reason: give up before mutating, never hold the tree
    echo "DEPLOY_ABORT $1"
    rm -f "$STOP" "$(target_of rockbox.m6).deploy-new" \
        "$(target_of m6-gaba-launch).deploy-new" "$(target_of m6-gabagool.sh).deploy-new"
    set_st "$2"
}
now() { cut -d' ' -f1 /proc/uptime | cut -d. -f1; }   # monotonic seconds; the wall clock can jump
hash() { sha256sum "$1" 2>/dev/null | sed 's/ .*//'; }

target_of() {
    case $1 in
        rockbox.m6) echo "$ROOT/data/local/br/opt/gabagool/rockbox.m6" ;;
        m6-gaba-launch) echo "$ROOT/usr/sbin/m6-gaba-launch" ;;
        m6-gabagool.sh) echo "$ROOT/etc/m6-gabagool.sh" ;;
        *) return 1 ;;
    esac
}
want_of() { grep -E "^[0-9a-f]{64}  $2\$" "$1" 2>/dev/null | sed 's/ .*//'; }

manifest_bad() {  # $1 = manifest, $2 = staged dir; 0 means bad (readable as `&&`)
    [ -s "$1" ] || return 0
    [ "$(wc -l < "$1")" -eq 3 ] || return 0
    for n in $NAMES; do
        want=$(want_of "$1" "$n")
        [ -n "$want" ] || return 0
        [ -s "$here/$2/$n" ] || return 0
        [ "$(hash "$here/$2/$n")" = "$want" ] || return 0
    done
    return 1
}   # returns 0 == bad, 1 == good
live_ok() {  # $1 = manifest; true only when all three targets hold its digests
    for n in $NAMES; do
        want=$(want_of "$1" "$n")
        [ -n "$want" ] || return 1
        [ "$(hash "$(target_of "$n")")" = "$want" ] || return 1
    done
    return 0
}

# Stage a verified copy beside each target so the swap window is a rename only.
stage_from() {  # $1 = source dir, $2 = manifest
    for n in $NAMES; do
        dst=$(target_of "$n")
        want=$(want_of "$2" "$n")
        [ -n "$want" ] || return 1
        mkdir -p "${dst%/*}" || return 1
        cat "$1/$n" > "$dst.deploy-new" || return 1
        chmod "$MODE" "$dst.deploy-new" || return 1
        chown root:root "$dst.deploy-new" 2>/dev/null || true
        [ -x "$dst.deploy-new" ] || return 1
        [ "$(hash "$dst.deploy-new")" = "$want" ] || return 1
    done
    return 0
}
commit_staged() {
    : > "$here/journal" || return 1
    for n in $NAMES; do
        dst=$(target_of "$n")
        # Journal first: after a reboot recovery must know which files may have
        # been swapped already, not just that a transaction was running.
        printf '%s %s\n' "$n" "$(hash "$dst.deploy-new")" >> "$here/journal" || return 1
        mv -f "$dst.deploy-new" "$dst" || { echo DEPLOY_RENAME_FAILED; return 1; }
    done
    sync
    return 0
}
drop_staged() {
    for n in $NAMES; do rm -f "$(target_of "$n").deploy-new"; done
}

# The supervisor stops its own child; we only observe that the launcher is gone.
launcher_quiet() {
    # A shadow drill has no live player; only the real tree can be busy.
    [ "$TOPMODE" = prod ] || return 0
    for d in /proc/[0-9]*; do
        [ "$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)" = "/usr/sbin/m6-gaba-launch --keep-card " ] ||
            continue
        n=0
        while [ "$n" -lt 15 ]; do
            kill -0 "${d#/proc/}" 2>/dev/null || break
            sleep 1; n=$((n + 1))
        done
        kill -0 "${d#/proc/}" 2>/dev/null && return 1
    done
    return 0
}

restore_originals() {
    set_st RESTORING || return 1
    make_stop || return 1
    take_exec || { abandon NO_EXCLUSIVE_ACCESS idle; return 1; }
    launcher_quiet || { abandon LAUNCHER_RUNNING FAILED; return 1; }
    manifest_bad "$here/old.sha256" old && { abandon BACKUP_BAD FAILED; return 1; }
    if ! live_ok "$here/old.sha256"; then
        stage_from "$here/old" "$here/old.sha256" ||
            { sleep 1; stage_from "$here/old" "$here/old.sha256"; } ||
            { drop_staged; echo DEPLOY_STAGE_FAILED; set_st FAILED; return 1; }
        commit_staged || { echo DEPLOY_RENAME_FAILED; set_st FAILED; return 1; }
        sync
    fi
    live_ok "$here/old.sha256" || { echo DEPLOY_RESTORE_UNVERIFIED; set_st FAILED; return 1; }
    # The power latch is an independent interlock; only an explicit request clears it.
    rm -f "$STOP"
    if [ "$CLEAR_POWER" = 1 ]; then rm -f "$POWER_LATCH"; fi
    sync
    set_st RESTORED
    echo DEPLOY_RESTORED
    return 0
}

install_new() {
    set_st INSTALLING || return 1
    make_stop || return 1
    take_exec || { abandon NO_EXCLUSIVE_ACCESS idle; return 1; }
    launcher_quiet || { abandon LAUNCHER_RUNNING FAILED; return 1; }
    stage_from "$here/new" "$here/new.sha256" ||
        { sleep 1; stage_from "$here/new" "$here/new.sha256"; } ||
        { drop_staged; echo DEPLOY_STAGE_FAILED; set_st FAILED; return 1; }
    commit_staged || { echo DEPLOY_RENAME_FAILED; set_st FAILED; return 1; }
    sync
    echo DEPLOY_INSTALLED
    return 0
}

supervise() {  # $1 = seconds from transaction start
    deadline=$1
    set_st ARMED
    while :; do
        case $(st) in
            RESTORED|FAILED|ACCEPTED) return 0 ;;
        esac
        if [ -e "$here/restore.req" ]; then
            rm -f "$here/restore.req"
            restore_originals; return 0
        fi
        if [ "$ROLLBACK_ONLY" = 1 ] && [ -e "$here/accept.req" ]; then
            rm -f "$here/accept.req"
            echo DEPLOY_ACCEPT_REFUSED_ROLLBACK_ONLY
        fi
        if [ "$ROLLBACK_ONLY" = 0 ] && [ -e "$here/accept.req" ] && [ "$(now)" -lt "$deadline" ] &&
           { [ "$(st)" = ACTIVE ] || [ "$(st)" = ARMED ]; }; then
            if live_ok "$here/new.sha256"; then
                rm -f "$STOP"
                set_st ACCEPTED
                echo "DEPLOY_ACCEPTED $(cat "$here/accept.req")"
                return 0
            fi
            echo DEPLOY_ACCEPT_HASH_MISMATCH
            restore_originals; return 1
        fi
        if live_ok "$here/new.sha256"; then
            [ "$(st)" = ARMED ] && set_st ACTIVE
        elif [ "$(st)" = ACTIVE ]; then
            echo DEPLOY_MISMATCH
            restore_originals; return 1
        fi
        if [ "$(now)" -ge "$deadline" ]; then
            echo DEPLOY_TIMEOUT
            restore_originals; return 1
        fi
        sleep "$POLL"
    done
}

# Boot-time (or operator) recovery, driven only by files on disk: safe to run
# repeatedly and never needs a live supervisor.
recover() {
    case $(st) in
        RESTORED|idle|none) echo "DEPLOY_RECOVER_NOTHING state=$(st)"; return 0 ;;
    esac
    echo "DEPLOY_RECOVER_START state=$(st) journal=$(wc -l < "$here/journal" 2>/dev/null)"
    restore_originals
}

run_session() {  # $1 = seconds, $2 = rollback-only
    ROLLBACK_ONLY=${M6_DEPLOY_ROLLBACK_ONLY-0}
DEBUG_STDERR=${M6_DEPLOY_DEBUG_STDERR-0}
# The player gate holds this for the whole player lifetime; a deployment may
# only run while it can take it, so no supervisor can start mid-swap.
    [ "${2-}" = rollback-only ] && ROLLBACK_ONLY=1
    if [ "$ROLLBACK_ONLY" = 1 ]; then
        [ "$TOPMODE" = prod ] && fail "rollback-only drills must run in a shadow directory"
        CLEAR_POWER=0
    else
        CLEAR_POWER=${M6_DEPLOY_CLEAR_POWER-0}
    fi
    take_lock || exit 1
    deadline=$(( $(now) + $1 ))
    manifest_bad "$here/old.sha256" old && fail "old manifest"
    manifest_bad "$here/new.sha256" new && fail "new manifest"
    live_ok "$here/old.sha256" || fail "targets are not the originals"
    BUDGET=$1
    rm -f "$here/accept.req" "$here/restore.req"
    : > "$here/watchdog.log"
    echo "DEPLOY_SESSION_STARTED here=$here budget=$BUDGET"
    if [ "$DEBUG_STDERR" = 1 ]; then
        {
            echo "DEPLOY_WATCHDOG_READY rollback_only=$ROLLBACK_ONLY"
            if ! install_new; then
                echo DEPLOY_INSTALL_FAILED
                restore_originals
                exit 1
            fi
            supervise "$deadline"
        }
    else
    {
        echo "DEPLOY_WATCHDOG_READY rollback_only=$ROLLBACK_ONLY"
        # Any failure after the marker exists must end with the originals back.
        if ! install_new; then
            echo DEPLOY_INSTALL_FAILED
            restore_originals
            release_lock
            exit 1
        fi
        supervise "$deadline"
    } >> "$here/watchdog.log" 2>&1
    fi
    release_lock
}

accept() {
    [ $# -eq 1 ] || fail "accept needs a commit id"
    [ "$(st)" = ACTIVE ] || fail "not ACTIVE (state=$(st))"
    [ -e "$here/accept.req" ] && fail "accept already requested"
    printf '%s\n' "$1" > "$here/accept.req"
    echo "DEPLOY_ACCEPT_REQUESTED $1"
}

request_restore() {
    case $(st) in
        RESTORED|FAILED|idle) restore_originals ;;
        *) : > "$here/restore.req"; echo DEPLOY_RESTORE_REQUESTED ;;
    esac
}

check_only() {
    manifest_bad "$here/old.sha256" old && fail "old manifest"
    manifest_bad "$here/new.sha256" new && fail "new manifest"
    found=0
    live_ok "$here/old.sha256" && { echo installed=original; found=1; }
    live_ok "$here/new.sha256" && { echo installed=candidate; found=1; }
    [ "$found" = 1 ] || { echo installed=mixed; echo DEPLOY_CHECK_MIXED; return 1; }
    echo "state=$(st)"
    echo check_ok
}

status() {
    echo "state=$(st)"
    echo "stop=$([ -e "$STOP" ] && echo yes || echo no)"
    echo "accept=$([ -e "$here/accept.req" ] && echo requested || echo none)"
    echo "root=${ROOT:-/}"
    echo "mode=$TOPMODE"
}

BUDGET=${M6_DEPLOY_BUDGET-120}
case "${1-}" in
    start) recover >/dev/null 2>&1; run_session "${2-$BUDGET}" "${3-}" ;;
    daemon) ( run_session "${2-$BUDGET}" ) & echo "DEPLOY_DAEMON_PID $!" ;;
    accept) shift; accept "$@" ;;
    restore) request_restore ;;
    recover) recover ;;
    check) check_only ;;
    status) status ;;
    *) echo "usage: $0 start [budget]|daemon [budget]|accept <commit>|restore|recover|check|status"; exit 2 ;;
esac
