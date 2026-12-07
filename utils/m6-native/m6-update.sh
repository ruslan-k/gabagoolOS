#!/bin/sh
# m6-update.sh -- replace one player binary on a rooted FiiO M6, atomically,
# with a verified backup and a read-back.  Dry run unless --apply is given.
#
#   m6-update.sh --serial S --player FILE --sha256 HEX --root DIR --target REL [--apply]
#
# The root is explicit on purpose: the production tree and a candidate tree
# differ only in that path, and a wrong default is how a test overwrites the
# player someone carries.  Every check is fail-closed; when the point of
# failure cannot be established the script says RECOVERY_REQUIRED and stops
# touching the tree instead of guessing a rollback.
set -eu
SERIAL=""; PLAYER=""; WANT_SHA=""; ROOT=""; TARGET_REL=""; APPLY=0
ADB=${ADB:-adb}
while [ $# -gt 0 ]; do
    case $1 in
        --serial) SERIAL=${2:-}; shift 2 ;;
        --player) PLAYER=${2:-}; shift 2 ;;
        --sha256) WANT_SHA=${2:-}; shift 2 ;;
        --root) ROOT=${2:-}; shift 2 ;;
        --target) TARGET_REL=${2:-}; shift 2 ;;
        --apply) APPLY=1; shift ;;
        *) echo "usage: $0 --serial S --player FILE --sha256 HEX --root DIR --target REL [--apply]" >&2; exit 2 ;;
    esac
done
for v in SERIAL PLAYER WANT_SHA ROOT TARGET_REL; do
    eval "val=\$$v"
    [ -n "$val" ] || { echo "FAIL: --$(echo $v | tr 'A-Z_' 'a-z-') is required" >&2; exit 2; }
done
[ -f "$PLAYER" ] || { echo "FAIL: player file '$PLAYER' does not exist" >&2; exit 2; }
[ ${#WANT_SHA} = 64 ] || { echo "FAIL: --sha256 must be 64 characters, got ${#WANT_SHA}" >&2; exit 2; }
[ -z "$(printf %s "$WANT_SHA" | tr -d '0123456789abcdef')" ] || {
    echo "FAIL: --sha256 must be lowercase hex" >&2; exit 2; }
# Paths are checked, not quoted around: a root or target with a quote, a
# space, a glob or a .. must never reach a root shell.
case $ROOT in /data/*) ;; *) echo "FAIL: --root must be under /data, got '$ROOT'" >&2; exit 2 ;; esac
[ -z "$(printf %s "$ROOT" | tr -d 'A-Za-z0-9._/-')" ] || { echo "FAIL: --root has characters that do not belong in a path" >&2; exit 2; }
case $TARGET_REL in /*) echo "FAIL: --target must be relative to --root" >&2; exit 2 ;; esac
[ -z "$(printf %s "$TARGET_REL" | tr -d 'A-Za-z0-9._/-')" ] || { echo "FAIL: --target has characters that do not belong in a path" >&2; exit 2; }
case $TARGET_REL in *..*) echo "FAIL: --target may not contain '..'" >&2; exit 2 ;; esac

TARGET="$ROOT/$TARGET_REL"
STAMP=$$
BAK="$TARGET.bak-$(date +%s)-$STAMP"
NEW="$TARGET.new-$STAMP"
REST="$TARGET.restore-$STAMP"
TMP="/data/local/tmp/m6-update-$STAMP.bin"

say() { echo "$*"; }
die() { echo "FAIL: $*" >&2; exit 1; }
recovery() { echo "RECOVERY_REQUIRED: $*" >&2; exit 1; }
dev() { "$ADB" -s "$SERIAL" shell "$@"; }
devroot() { "$ADB" -s "$SERIAL" shell "su -c '$*'"; }
remote_sha1() { # a path in, a sha1 or nothing out; a failed remote call is not a crash
    raw=$(devroot "sha1sum $1" 2>/dev/null || true)
    printf %s "$raw" | tr -d '\r' | cut -d' ' -f1
}
ok_sha1() { [ -n "$1" ] && [ ${#1} = 40 ] \
    && [ -z "$(printf %s "$1" | tr -d '0123456789abcdef')" ]; }

# --- one private snapshot: the identity we check is the identity we push
snap=$(mktemp "${TMPDIR:-/tmp}/m6-update.XXXXXX")
trap 'rm -f "$snap"' EXIT INT TERM
cp "$PLAYER" "$snap" || die "could not snapshot $PLAYER"
have=$(sha256sum "$snap" | cut -d' ' -f1)
[ "$have" = "$WANT_SHA" ] || die "player sha256 is $have, not $WANT_SHA"
local_sha1=$(sha1sum "$snap" | cut -d' ' -f1)
size=$(wc -c < "$snap")
say "artifact: $size bytes, sha256 $(printf %s "$WANT_SHA" | cut -c1-16)..."

# --- who are we talking to
[ "$("$ADB" -s "$SERIAL" get-state 2>/dev/null || true)" = "device" ] || die "no device on serial '$SERIAL'"
model=$(dev getprop ro.product.model | tr -d '\r')
board=$(dev getprop ro.product.device | tr -d '\r')
[ "$model" = "FiiO M6" ] || die "device model is '$model', not 'FiiO M6'"
[ "$board" = "smdk7270" ] || die "board is '$board', not 'smdk7270'"
[ "$(devroot id -u | tr -d '\r')" = "0" ] || die "no root on the device (su -c id -u did not say 0)"
say "device: $model ($board), serial $SERIAL, root ok"

# --- the tree we are updating
[ "$(dev "test -f $TARGET && echo yes" | tr -d '\r')" = "yes" ] || die "no player at $TARGET"
old_sha=$(remote_sha1 "$TARGET")
ok_sha1 "$old_sha" || die "could not read a valid sha1 of $TARGET"
say "current player sha1: $old_sha"
if [ "$old_sha" = "$local_sha1" ]; then
    say "ALREADY_INSTALLED: $TARGET already holds this artifact"
    exit 0
fi

old_size=$(devroot "wc -c < $TARGET" | tr -d ' \r')
case $old_size in ''|*[!0-9]*) die "could not read the size of $TARGET" ;; esac
avail=$(devroot "df -k $ROOT" | tail -n 1 | tr -s ' ' | cut -d' ' -f4)
case $avail in ''|*[!0-9]*) die "could not read free space on $ROOT; refusing to guess" ;; esac
need_kb=$(( (old_size + size) / 1024 + 8192 ))
[ "$avail" -ge "$need_kb" ] || die "only ${avail} kB free on $ROOT, need ${need_kb} kB for backup and staging"

cap=$(devroot "cat /sys/class/power_supply/battery/capacity" | tr -d ' \r')
status=$(devroot "cat /sys/class/power_supply/battery/status" | tr -d ' \r')
case $cap in ''|*[!0-9]*) die "no battery capacity reading; refusing to write blind" ;; esac
[ "$cap" -le 100 ] || die "battery capacity $cap is out of range"
[ -n "$status" ] || die "no battery status reading; refusing to write blind"
if [ "$cap" -lt 25 ] && [ "$status" != "Charging" ] && [ "$status" != "Full" ]; then
    die "battery at $cap% and not charging; an interrupted write is not worth it"
fi
say "battery: $cap%, $status"

if [ "$APPLY" = 0 ]; then
    say "dry run: would back up $TARGET to $BAK, push $size bytes, stage as $NEW, sync, rename, read back sha1"
    exit 0
fi

# --- nothing may already sit on our names
[ "$(dev "test -e $BAK -o -e $NEW -o -e $REST; echo \$?" | tr -d '\r')" = "1" ] || \
    die "a staging or backup path already exists; refusing to reuse it"

# --- push and verify before touching anything at the target
"$ADB" -s "$SERIAL" push "$snap" "$TMP" >/dev/null || die "push failed"
pushed=$(remote_sha1 "$TMP")
[ "$pushed" = "$local_sha1" ] || { devroot "rm -f $TMP" || true; die "pushed copy has sha1 '$pushed', expected $local_sha1"; }
say "pushed copy verified by sha1: $pushed"

devroot "cp -p $TARGET $BAK" || die "backup copy failed"
bak_sha=$(remote_sha1 "$BAK")
[ "$bak_sha" = "$old_sha" ] || die "backup sha1 $bak_sha does not match the player it copied ($old_sha)"
say "backup: $BAK, sha1 verified"

devroot "cp -p $TMP $NEW" || die "staging copy failed"
# The launcher refuses a player it does not own: pushed files belong to the
# adb shell user, so the mode and the owner are set here, not inherited.
devroot "chown 0:0 $NEW" || { devroot "rm -f $NEW $TMP" || true; die "could not make the staged binary root-owned"; }
devroot "chmod 755 $NEW" || { devroot "rm -f $NEW $TMP" || true; die "could not make the staged binary executable"; }
owner_mode=$(devroot "stat -c %u:%a $NEW" | tr -d ' \r')
[ "$owner_mode" = "0:755" ] || { devroot "rm -f $NEW $TMP" || true; die "staged binary is '$owner_mode', expected '0:755'"; }
staged_sha=$(remote_sha1 "$NEW")
[ "$staged_sha" = "$local_sha1" ] || { devroot "rm -f $NEW $TMP" || true; die "staged copy has sha1 '$staged_sha', expected $local_sha1"; }
devroot "sync" || die "pre-commit sync failed; nothing was replaced"
say "staged copy verified and flushed"

# --- the only moment the target changes
devroot "mv $NEW $TARGET" || recovery "rename reported failure; the target may be either binary. Backup at $BAK"
devroot "sync" || recovery "replacement flushed badly; target state unknown. Backup at $BAK"

done_sha=$(remote_sha1 "$TARGET")
ok_sha1 "$done_sha" || recovery "could not read the target back; not guessing a rollback. Backup at $BAK"
done_mode=$(devroot "stat -c %u:%a $TARGET" | tr -d ' \r')
[ "$done_mode" = "0:755" ] || say "warning: $TARGET is '$done_mode', the launcher wants '0:755'"
if [ "$done_sha" = "$local_sha1" ]; then
    devroot "rm -f $TMP" || true
    say "INSTALLED: $TARGET, sha1 verified $done_sha"
    say "offline rollback: su -c 'cp -p $BAK $TARGET' (backup sha1 $old_sha)"
    exit 0
fi
if [ "$done_sha" = "$old_sha" ]; then
    die "read-back still shows the old binary; the target was not replaced (backup left at $BAK)"
fi
say "read-back sha1 $done_sha is neither old nor new; restoring the backup atomically"
devroot "cp -p $BAK $REST" || recovery "could not stage the backup; target is at $done_sha, backup at $BAK"
rest_sha=$(remote_sha1 "$REST")
[ "$rest_sha" = "$old_sha" ] || recovery "staged restore has sha1 '$rest_sha'; backup at $BAK"
devroot "sync" || recovery "could not flush the staged restore; backup at $BAK"
devroot "mv $REST $TARGET" || recovery "restore rename failed; you have $REST and $BAK"
devroot "sync" || recovery "restore flushed badly; check $TARGET against $BAK"
after=$(remote_sha1 "$TARGET")
[ "$after" = "$old_sha" ] || recovery "restored target reads '$after', expected $old_sha; backup at $BAK"
devroot "rm -f $TMP" || true
say "RESTORED: $TARGET holds the old binary again (sha1 $old_sha); backup at $BAK"
die "target read back wrong ($done_sha) and was RESTORED to the old binary ($old_sha)"
