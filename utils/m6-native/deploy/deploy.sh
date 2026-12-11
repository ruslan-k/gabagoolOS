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
    if [ ! -e "$here/committed.sha256" ]; then
        cp -a "$here/old.sha256" "$here/committed.sha256" || exit 1
    fi
    TOPMODE=shadow
    POWER_LATCH=$SHADOW/power-request
    STOP=$SHADOW/deploy-stop
    EXEC_LOCK=$SHADOW/player-exec.lock
elif [ "${M6_DEPLOY_TEST-0}" = 1 ]; then
    [ -n "${M6_DEPLOY_ROOT-}" ] || { echo "DEPLOY_FAIL test mode needs M6_DEPLOY_ROOT"; exit 1; }
    ROOT=$(cd "$M6_DEPLOY_ROOT" 2>/dev/null && pwd -P) || exit 1
    [ "$ROOT" != / ] || { echo "DEPLOY_FAIL test root cannot be production"; exit 1; }
    TESTMODE=1
    here=${M6_DEPLOY_STATE_DIR:-$here}
    TOPMODE=test
else
    ROOT=
fi

if [ "$TOPMODE" = prod ]; then
    # Never let environment variables redirect a production transaction to a
    # volatile or shadow path. The gate reads this same persistent directory.
    [ "${M6_DEPLOY_ROLLBACK_ONLY-0}" = 0 ] || { echo "DEPLOY_FAIL rollback-only drills must run in a shadow directory"; exit 1; }
    [ -z "${M6_DEPLOY_STATE_DIR-}${M6_DEPLOY_LOCK-}${M6_DEPLOY_EXEC_LOCK-}${M6_DEPLOY_STOP-}" ] ||
        { echo "DEPLOY_FAIL production path override"; exit 1; }
    [ -z "${M6_POWER_LATCH+x}${M6_DEPLOY_MODE+x}${M6_DEPLOY_FLOCK+x}${M6_DEPLOY_CLEAR_POWER+x}${M6_DEPLOY_POLL+x}" ] ||
        { echo "DEPLOY_FAIL production safety override"; exit 1; }
    here=/data/m6-deploy/prod
    STOP=/run/m6-deploy-stop
fi

NAMES="rockbox.m6 m6-gaba-launch m6-gabagool.sh"
PREPARED=$here/prepared
PROOF=$here/proof
CLEAR_POWER=${M6_DEPLOY_CLEAR_POWER-0}
ROLLBACK_ONLY=${M6_DEPLOY_ROLLBACK_ONLY-0}
DEBUG_STDERR=${M6_DEPLOY_DEBUG_STDERR-0}
# Two global locks, the same files the gate uses:
#   EXEC  — exclusive for the whole transaction; the gate holds it while a player
#           runs, so taking it proves no player can start or exist.
#   DEPLOY — proves "a transaction runs"; the gate takes it shared.
# The files live in /run so a reboot clears them; the state they guard does not.
case $TOPMODE in
    prod) DEPLOY_LOCK=/run/m6-deploy.lock ;;
    shadow) DEPLOY_LOCK=$SHADOW/deploy.lock ;;
    test) DEPLOY_LOCK=${M6_DEPLOY_LOCK-/run/m6-deploy.lock} ;;
esac
if [ -z "$EXEC_LOCK" ]; then
    case $TOPMODE in
        prod) EXEC_LOCK=/run/m6-player-exec.lock ;;
        *) EXEC_LOCK=$here/player-exec.lock ;;
    esac
fi
FLOCK=${M6_DEPLOY_FLOCK-flock}
fail() { echo "DEPLOY_FAIL $*"; exit 1; }
st() {
    if [ -s "$here/state" ]; then cat "$here/state"
    elif [ -e "$here/journal" ]; then echo unknown   # missing state is never "clean"
    else echo idle
    fi
}
durable() { [ "$TOPMODE" = test ] || sync; }
set_st() {
    (printf '%s\n' "$1" > "$here/state.tmp") && durable &&
        mv -f "$here/state.tmp" "$here/state" && durable &&
        [ "$(cat "$here/state")" = "$1" ]
}
publish_committed() {  # $1 = manifest, while we own the exclusive mutation lock
    [ -s "$1" ] || return 1
    src_hash=$(hash "$1") || return 1
    (cat "$1" > "$here/committed.tmp") || return 1
    tmp_hash=$(hash "$here/committed.tmp") || return 1
    [ "$src_hash" = "$tmp_hash" ] && durable &&
        mv -f "$here/committed.tmp" "$here/committed.sha256" && durable || return 1
    live_hash=$(hash "$here/committed.sha256") || return 1
    [ "$src_hash" = "$live_hash" ]
}
make_stop() {
    ( : > "$STOP" ) && [ -e "$STOP" ] || { echo DEPLOY_STOP_FAILED; return 1; }
    durable
}
clear_stop() { rm -f "$STOP" && [ ! -e "$STOP" ]; }
take_lock() {
    # A kernel lock is released after SIGKILL/reboot; a persistent mkdir owner
    # would strand recovery forever after a crash.
    [ -d "$here" ] || { echo DEPLOY_BUSY_NO_SESSION; return 1; }
    exec 6>>"$here/task.lock" || { echo DEPLOY_BUSY; return 1; }
    $FLOCK -x -n 6 || { echo DEPLOY_BUSY; exec 6>&-; return 1; }
}
take_mutation_lock() {  # exclusive: no player may run while we hold it
    exec 8>>"$DEPLOY_LOCK" && $FLOCK -x -n 8 || { echo DEPLOY_GLOBAL_BUSY; return 1; }
    exec 7>>"$EXEC_LOCK" || { echo DEPLOY_EXEC_LOCK_FAILED; exec 8>&-; return 1; }
    command -v "${FLOCK%% *}" >/dev/null 2>&1 || { echo DEPLOY_FLOCK_MISSING; exec 7>&-; exec 8>&-; return 1; }
    $FLOCK -n -x 7 || { echo DEPLOY_PLAYER_RUNNING; exec 7>&-; exec 8>&-; return 1; }
    exec_fd_open=7
    return 0
}
release_lock() {
    # Locks are released by dropping the fds, never by deleting the files: a
    # deleted lock file would let two owners hold different inodes.
    [ -n "${exec_fd_open-}" ] && eval "exec ${exec_fd_open}>&-" 2>/dev/null
    exec_fd_open=
    eval "exec 8>&-" 2>/dev/null
    eval "exec 6>&-" 2>/dev/null
}
abandon() {  # $1 = reason, $2 = state
    # A hold is only removed for the state we can vouch for: `idle` means the
    # originals are proven intact. MIXED/FAILED keep the hold, because a mixed
    # tree must not be launched and must stay blocked until a real restore wins.
    echo "DEPLOY_ABORT $1"
    for n in $NAMES; do rm -f "$(target_of "$n").deploy-new"; done
    set_st "$2"
    [ "$2" = idle ] && rm -f "$STOP"
    return 1
}
now() { cut -d' ' -f1 /proc/uptime | cut -d. -f1; }   # monotonic seconds; the wall clock can jump
hash() {
    result=$(sha256sum "$1" 2>/dev/null) || return 1
    digest=${result%% *}
    [ "${#digest}" -eq 64 ] || return 1
    case $digest in *[!0-9a-f]*) return 1 ;; esac
    printf '%s\n' "$digest"
}

target_of() {
    case $1 in
        rockbox.m6) echo "$ROOT/data/local/br/opt/gabagool/rockbox.m6" ;;
        m6-gaba-launch) echo "$ROOT/usr/sbin/m6-gaba-launch" ;;
        m6-gabagool.sh) echo "$ROOT/etc/m6-gabagool.sh" ;;
        *) return 1 ;;
    esac
}
want_of() {  # manifest entries look like "<64 hex>  <name>"
    awk -v n="$2" 'NF == 2 && $2 == n && length($1) == 64 { print $1; exit }' "$1" 2>/dev/null
}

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
    [ -s "$1" ] && [ "$(wc -l < "$1")" -eq 3 ] || return 1
    for n in $NAMES; do
        want=$(want_of "$1" "$n")
        [ -n "$want" ] || return 1
        target=$(target_of "$n")
        [ -f "$target" ] && [ -x "$target" ] || return 1
        got=$(hash "$target") || return 1
        [ "$got" = "$want" ] || return 1
    done
    return 0
}

prepared_ok() {
    # Explicit maintenance transition written by prepare; it prevents a stale
    # INSTALLING state from being adopted by an unrelated start.
    [ -s "$PREPARED" ] || return 1
    p_old=$(sed -n '1p' "$PREPARED") || return 1
    p_new=$(sed -n '2p' "$PREPARED") || return 1
    [ -n "$p_old" ] && [ -n "$p_new" ] &&
        [ "$p_old" = "$(hash "$here/old.sha256")" ] &&
        [ "$p_new" = "$(hash "$here/new.sha256")" ]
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
    durable || return 1
    return 0
}
commit_staged() {
    ( : > "$here/journal" ) && durable || return 1
    for n in $NAMES; do
        dst=$(target_of "$n")
        # Journal the verified staged bytes before each rename; live_ok proved
        # them, so a missing file here is a bug, not a retry.
        staged=$(hash "$dst.deploy-new") || { echo "DEPLOY_JOURNAL_MISSING $n"; return 1; }
        printf '%s %s\n' "$n" "$staged" | cat >> "$here/journal" || return 1
        durable || return 1
        mv -f "$dst.deploy-new" "$dst" && durable || { echo DEPLOY_RENAME_FAILED; return 1; }
    done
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

# Order: a restore must FIRST prove the machine is ours. Lock or player refusal
# is a pre-mutation abort and leaves any existing hold alone (a hold on a mixed
# tree is protective); only after exclusive ownership may the hold be dropped,
# and only after all three originals are verified again.
restore_originals() {
    # A crashed owner loses kernel locks, but leaves the durable state and
    # backup. Publish RESTORING/STOP before waiting for a running gate to exit.
    set_st RESTORING || return 1
    make_stop || return 1
    if [ "${own_exec-0}" != 1 ]; then
        recovery_started=$(now)
        until take_mutation_lock; do
            [ "$(now)" -lt "$((recovery_started + ${M6_DEPLOY_RECOVER_WAIT-120}))" ] || { echo "DEPLOY_ABORT NO_EXCLUSIVE_ACCESS"; return 1; }
            sleep 1
        done
    fi
    launcher_quiet || { abandon LAUNCHER_RUNNING MIXED; return 1; }
    manifest_bad "$here/old.sha256" old && { abandon BACKUP_BAD MIXED; return 1; }
    if ! live_ok "$here/old.sha256"; then
        stage_from "$here/old" "$here/old.sha256" ||
            { sleep 1; stage_from "$here/old" "$here/old.sha256"; } ||
            { drop_staged; echo DEPLOY_STAGE_FAILED; set_st MIXED; return 1; }
        commit_staged || { echo DEPLOY_RENAME_FAILED; set_st MIXED; return 1; }
        sync
    fi
    live_ok "$here/old.sha256" || { echo DEPLOY_RESTORE_UNVERIFIED; set_st MIXED; return 1; }
    publish_committed "$here/old.sha256" || { echo DEPLOY_COMMITTED_UNVERIFIED; set_st MIXED; return 1; }
    set_st RESTORED || { echo DEPLOY_STATE_UNVERIFIED; set_st MIXED; return 1; }
    clear_stop || { echo DEPLOY_STOP_STUCK; return 1; }
    if [ "$CLEAR_POWER" = 1 ]; then rm -f "$POWER_LATCH"; fi
    sync
    echo DEPLOY_RESTORED
    return 0
}

install_new() {
    # Publish the intent and request quiescence *before* seeking exclusive
    # DEPLOY. A running gate holds that lock shared until its supervisor exits.
    set_st INSTALLING || return 1
    make_stop || return 1
    while ! take_mutation_lock; do
        [ "$(now)" -lt "$deadline" ] || { echo DEPLOY_ABORT NO_EXCLUSIVE_ACCESS; return 1; }
        sleep 1
    done
    own_exec=1
    launcher_quiet || { abandon LAUNCHER_RUNNING MIXED; return 1; }
    if ! live_ok "$here/new.sha256"; then
        stage_from "$here/new" "$here/new.sha256" ||
            { sleep 1; stage_from "$here/new" "$here/new.sha256"; } ||
            { drop_staged; echo DEPLOY_STAGE_FAILED; set_st FAILED; return 1; }
    fi
    commit_staged || { echo DEPLOY_RENAME_FAILED; set_st FAILED; return 1; }
    sync
    echo DEPLOY_INSTALLED
    return 0
}

supervise() {  # $1 = absolute deadline in monotonic seconds
    deadline=$1
    set_st ARMED || { echo DEPLOY_STATE_UNVERIFIED; restore_originals; return 1; }
    while :; do
        case $(st) in
            RESTORED|ACCEPTED) return 0 ;;
            # FAILED/MIXED stay, but the hold stays with them: nothing runs.
            FAILED|MIXED) return 1 ;;
        esac
        if [ -e "$here/restore.req" ]; then
            rm -f "$here/restore.req"
            restore_originals && return 0
            return 1
        fi
        if [ "$ROLLBACK_ONLY" = 1 ] && [ -e "$here/accept.req" ]; then
            rm -f "$here/accept.req"
            echo DEPLOY_ACCEPT_REFUSED_ROLLBACK_ONLY
        fi
        # The request file is untrusted; CLI refusal alone cannot block prod accept.
        if [ "$ROLLBACK_ONLY" = 0 ] && [ -e "$here/accept.req" ] && [ "$(now)" -lt "$deadline" ] &&
           { [ "$(st)" = ACTIVE ] || [ "$(st)" = ARMED ]; }; then
            if [ "$TOPMODE" = prod ] && ! proof_ok; then
                echo DEPLOY_ACCEPT_PROOF_REQUIRED
                rm -f "$here/accept.req"
            elif live_ok "$here/new.sha256"; then
                # The gate needs the new committed digest on the persistent
                # filesystem before ACCEPTED permits any new player launch.
                if publish_committed "$here/new.sha256" && set_st ACCEPTED; then
                    clear_stop || { echo DEPLOY_STOP_STUCK; return 1; }
                    sync
                    echo "DEPLOY_ACCEPTED $(cat "$here/accept.req")"
                    return 0
                fi
                echo DEPLOY_STATE_UNVERIFIED
                restore_originals && return 1
                return 1
            else
                echo DEPLOY_ACCEPT_HASH_MISMATCH
                restore_originals && return 1
                return 1
            fi
        fi
        if live_ok "$here/new.sha256"; then
            [ "$(st)" = ARMED ] && { set_st ACTIVE || { echo DEPLOY_STATE_UNVERIFIED; restore_originals; return 1; }; }
        elif [ "$(st)" = ACTIVE ]; then
            echo DEPLOY_MISMATCH
            restore_originals && return 1
            return 1
        fi
        if [ "$(now)" -ge "$deadline" ]; then
            echo DEPLOY_TIMEOUT
            restore_originals && return 1
            return 1
        fi
        sleep "$POLL"
    done
}

# Operator/boot recovery, driven only by files on disk. RESUMED is different from
# install: it takes exclusive ownership first and never assumes a mixed tree is
# fatal for the originals.
recover() {
    take_lock || return 1
    case $(st) in
        RESTORED)
            if live_ok "$here/committed.sha256"; then
                clear_stop || { echo DEPLOY_STOP_STUCK; release_lock; return 1; }
                echo "DEPLOY_RECOVER_NOTHING state=RESTORED"; release_lock; return 0
            fi ;;
        ACCEPTED)
            if live_ok "$here/committed.sha256"; then
                clear_stop || { echo DEPLOY_STOP_STUCK; release_lock; return 1; }
                echo "DEPLOY_RECOVER_NOTHING state=ACCEPTED"; release_lock; return 0
            fi
            echo "DEPLOY_ACCEPTED_DRIFTED" ;;
        idle)
            if [ ! -e "$here/old.sha256" ]; then
                echo "DEPLOY_RECOVER_NOTHING state=idle"; release_lock; return 0
            fi ;;
    esac
    echo "DEPLOY_RECOVER_START state=$(st) journal=$(wc -l < "$here/journal" 2>/dev/null)"
    own_exec=0
    restore_originals
    rc=$?
    release_lock
    return "$rc"
}

# A deliberately reversible maintenance transition.  It publishes INSTALLING
# and STOP but does not touch a target; the gate may then release its locks.
prepare() {
    take_lock || return 1
    case $(st) in
        RESTORED|ACCEPTED) ;;
        *) release_lock; fail "prepare needs a terminal state (state=$(st))" ;;
    esac
    manifest_bad "$here/old.sha256" old && { release_lock; fail "old manifest"; }
    manifest_bad "$here/new.sha256" new && { release_lock; fail "new manifest"; }
    [ "$(hash "$here/committed.sha256")" = "$(hash "$here/old.sha256")" ] ||
        { release_lock; fail "committed triple is not the old snapshot"; }
    live_ok "$here/old.sha256" || { release_lock; fail "targets are not the originals"; }
    set_st INSTALLING || { release_lock; fail "state not durable"; }
    make_stop || { release_lock; fail "stop not durable"; }
    ( hash "$here/old.sha256"; hash "$here/new.sha256" ) > "$here/prepared.tmp" || {
        release_lock; fail "cannot write prepared marker"; }
    durable && mv -f "$here/prepared.tmp" "$PREPARED" && durable &&
        [ -s "$PREPARED" ] || { release_lock; fail "prepared marker not durable"; }
    sync
    echo DEPLOY_PREPARED
    release_lock
    return 0
}

rollback() {
    take_lock || return 1
    case $(st) in
        ACCEPTED|ACTIVE|ARMED) ;;
        *) release_lock; fail "rollback needs a held new triple (state=$(st))" ;;
    esac
    manifest_bad "$here/old.sha256" old && { release_lock; fail "old manifest"; }
    [ "$(hash "$here/committed.sha256")" = "$(hash "$here/new.sha256")" ] ||
        { release_lock; fail "committed triple is not the new snapshot"; }
    live_ok "$here/new.sha256" || { release_lock; fail "live triple is not the new snapshot"; }
    own_exec=0
    restore_originals
    rc=$?
    release_lock
    return "$rc"
}

run_session() {  # $1 = seconds, $2 = rollback-only
    ROLLBACK_ONLY=${M6_DEPLOY_ROLLBACK_ONLY-0}
    [ "${2-}" = rollback-only ] && ROLLBACK_ONLY=1
    if [ "$ROLLBACK_ONLY" = 1 ]; then
        [ "$TOPMODE" = prod ] && fail "rollback-only drills must run in a shadow directory"
        CLEAR_POWER=0
    else
        CLEAR_POWER=${M6_DEPLOY_CLEAR_POWER-0}
    fi
    take_lock || exit 1
    case $1 in ''|*[!0-9]*) release_lock; fail "invalid budget" ;; esac
    deadline=$(( $(now) + $1 ))
    manifest_bad "$here/old.sha256" old && { release_lock; fail "old manifest"; }
    manifest_bad "$here/new.sha256" new && { release_lock; fail "new manifest"; }
    [ -s "$here/committed.sha256" ] || { release_lock; fail "missing committed triple"; }
    committed_hash=$(hash "$here/committed.sha256") || { release_lock; fail "committed hash unavailable"; }
    old_hash=$(hash "$here/old.sha256") || { release_lock; fail "old hash unavailable"; }
    [ "$committed_hash" = "$old_hash" ] ||
        { release_lock; fail "old snapshot differs from committed triple"; }
    if [ "$TOPMODE" = prod ]; then
        case $(st) in
            RESTORED|ACCEPTED) ;;
            INSTALLING)
                prepared_ok || { release_lock; fail "unprepared INSTALLING state"; } ;;
            *) release_lock; fail "production session not terminal" ;;
        esac
    fi
    live_ok "$here/committed.sha256" || { release_lock; fail "targets are not the originals"; }
    durable || { release_lock; fail "snapshot not durable"; }
    BUDGET=$1
    rm -f "$here/accept.req" "$here/restore.req" &&
        [ ! -e "$here/accept.req" ] && [ ! -e "$here/restore.req" ] && durable ||
        { release_lock; fail "cannot clear stale requests"; }
    ( : > "$here/watchdog.log" ) || { release_lock; fail "cannot log transaction"; }
    echo "DEPLOY_SESSION_STARTED here=$here budget=$BUDGET"
    if [ "$DEBUG_STDERR" = 1 ]; then
        {
            echo "DEPLOY_WATCHDOG_READY rollback_only=$ROLLBACK_ONLY"
            if ! install_new; then
                echo DEPLOY_INSTALL_FAILED
                restore_originals
                release_lock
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
    rc=$?
    release_lock
    return "$rc"
}

proof_ok() {
    # Production acceptance is a separate permission from a hash match.  A
    # proof is emitted by the candidate runner after real playback; a stale or
    # different artifact is rejected here, and the target is rehashed again by
    # the supervisor's committed manifest before any launch.
    [ -s "$PROOF" ] || return 1
    p_sha=$(awk -F= '$1 == "artifact_sha256" { print $2; exit }' "$PROOF")
    p_size=$(awk -F= '$1 == "artifact_size" { print $2; exit }' "$PROOF")
    p_display=$(awk -F= '$1 == "display_ready" { print $2; exit }' "$PROOF")
    p_frames=$(awk -F= '$1 == "frames" { print $2; exit }' "$PROOF")
    p_audio=$(awk -F= '$1 == "audio_started" { print $2; exit }' "$PROOF")
    p_controls=$(awk -F= '$1 == "controls" { print $2; exit }' "$PROOF")
    p_soak=$(awk -F= '$1 == "soak_seconds" { print $2; exit }' "$PROOF")
    [ "$p_sha" = "$(want_of "$here/new.sha256" rockbox.m6)" ] &&
        [ "$p_size" = "$(wc -c < "$here/new/rockbox.m6")" ] &&
        [ "$p_display" = 1 ] && [ "${p_frames:-0}" -ge 1 ] &&
        [ "$p_audio" = 1 ] && [ "$p_controls" = pass ] &&
        [ "${p_soak:-0}" -ge 30 ]
}

accept() {
    [ $# -eq 1 ] || fail "accept needs a commit id"
    if [ "$TOPMODE" = prod ]; then
        proof_ok || fail "production accept requires exact candidate runtime proof"
    fi
    [ "$(st)" = ACTIVE ] || fail "not ACTIVE (state=$(st))"
    [ -e "$here/accept.req" ] && fail "accept already requested"
    (printf '%s\n' "$1" > "$here/accept.req.tmp") &&
        mv -f "$here/accept.req.tmp" "$here/accept.req" &&
        [ "$(cat "$here/accept.req")" = "$1" ] && durable || fail "accept request not durable"
    echo "DEPLOY_ACCEPT_REQUESTED $1"
}

request_restore() {
    case $(st) in
        RESTORED|FAILED|MIXED|idle) recover ;;
        ACCEPTED) fail "accepted deployment: roll back explicitly with 'recover' after moving state" ;;
        *) ( : > "$here/restore.req.tmp" ) &&
           mv -f "$here/restore.req.tmp" "$here/restore.req" &&
           [ -e "$here/restore.req" ] && durable || fail "restore request not durable"
           echo DEPLOY_RESTORE_REQUESTED ;;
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
# The session runs relative to the caller's directory; a relative CALLER_CWD
# then points wherever the script went next and `sh "$0"` re-execs the wrong
# file. Pin it absolute before any cd.
CALLER_CWD=$(pwd -P)
export CALLER_CWD
case "${1-}" in
    start) run_session "${2-$BUDGET}" "${3-}" ;;
    daemon) ( run_session "${2-$BUDGET}" ) & echo "DEPLOY_DAEMON_PID $!" ;;
    prepare) prepare ;;
    rollback) rollback ;;
    accept) shift; accept "$@" ;;
    restore) request_restore ;;
    recover) recover ;;
    check) check_only ;;
    status) status ;;
    *) echo "usage: $0 start [budget]|daemon [budget]|prepare|rollback|accept <commit>|restore|recover|check|status"; exit 2 ;;
esac
