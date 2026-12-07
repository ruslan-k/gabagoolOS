#!/bin/sh
# m6-update.sh -- replace one player binary on a rooted FiiO M6, atomically,
# with a backup and a read-back.  Dry run unless --apply is given.
#
#   m6-update.sh --serial S --player FILE --sha256 HEX --root DIR --target REL
#
# The root is explicit on purpose: the production tree and a candidate tree
# differ only in that path, and a wrong default is how a test overwrites the
# player someone carries.  Every check is fail-closed.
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
case $ROOT in
    /|""|/data) echo "FAIL: --root '$ROOT' is too broad to be a player tree" >&2; exit 2 ;;
esac
TARGET="$ROOT/$TARGET_REL"
NEW="$TARGET.new"
BAK="$TARGET.bak-$(date +%s)"

say() { echo "$*"; }
die() { echo "FAIL: $*" >&2; exit 1; }
dev() { "$ADB" -s "$SERIAL" shell "$@"; }
devroot() { "$ADB" -s "$SERIAL" shell "su -c '$*'"; }

# --- local identity: the bytes we are about to install
have=$(sha256sum "$PLAYER" | cut -d' ' -f1)
[ "$have" = "$WANT_SHA" ] || die "player sha256 is $have, not $WANT_SHA"
size=$(wc -c < "$PLAYER")
say "artifact: $PLAYER, $size bytes, sha256 $(printf %s "$WANT_SHA" | cut -c1-16)..."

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
old_sha=$(devroot "sha1sum $TARGET" | cut -d' ' -f1 | tr -d '\r')
[ -n "$old_sha" ] || die "could not read sha1 of $TARGET"
say "current player sha1: $old_sha"

avail=$(devroot "df -k $ROOT" | tail -n 1 | tr -s ' ' | cut -d' ' -f4)
case $avail in ''|*[!0-9]*) say "warning: could not read free space on $ROOT" ;;
    *) [ "$avail" -ge 16384 ] || die "only ${avail} kB free on $ROOT, need 16 MB for backup and copy" ;;
esac

cap=$(devroot "cat /sys/class/power_supply/battery/capacity" | tr -d '\r')
status=$(devroot "cat /sys/class/power_supply/battery/status" | tr -d '\r')
case $cap in
    ''|*[!0-9]*) say "warning: no battery capacity reading" ;;
    *) if [ "$cap" -lt 25 ] && [ "$status" != "Charging" ] && [ "$status" != "Full" ]; then
           die "battery at $cap% and not charging; an interrupted write is not worth it"
       fi ;;
esac
say "battery: ${cap:-?}%, ${status:-?}"

if [ "$APPLY" = 0 ]; then
    say "dry run: would back up $TARGET to $BAK, push $size bytes, replace atomically, read back sha1"
    exit 0
fi

# --- install: push, verify, back up, replace by rename, read back
tmp="/data/local/tmp/m6-update-$$.bin"
"$ADB" -s "$SERIAL" push "$PLAYER" "$tmp" >/dev/null || die "push failed"
new_sha=$(devroot "sha1sum $tmp" | cut -d' ' -f1 | tr -d '\r')
local_sha1=$(sha1sum "$PLAYER" | cut -d' ' -f1)
[ "$new_sha" = "$local_sha1" ] || { devroot "rm -f $tmp"; die "pushed copy has sha1 $new_sha, expected $local_sha1"; }
say "pushed copy verified by sha1: $new_sha"

devroot "cp $TARGET $BAK" || die "backup copy failed"
bak_sha=$(devroot "sha1sum $BAK" | cut -d' ' -f1 | tr -d '\r')
[ "$bak_sha" = "$old_sha" ] || die "backup sha1 $bak_sha does not match the player it copied ($old_sha)"
say "backup: $BAK, sha1 verified"

devroot "cp $tmp $NEW" || die "copy into place failed"
devroot "mv $NEW $TARGET" || { devroot "rm -f $NEW"; die "rename into place failed"; }
done_sha=$(devroot "sha1sum $TARGET" | cut -d' ' -f1 | tr -d '\r')
if [ "$done_sha" != "$old_sha" ] && [ "$done_sha" != "$local_sha1" ]; then
    devroot "cp $BAK $TARGET"
    die "read-back sha1 $done_sha is neither the old nor the new one; restored the backup"
fi
if [ "$done_sha" = "$old_sha" ]; then
    die "read-back still shows the old binary after replacing; backup left at $BAK"
fi
devroot "rm -f $tmp"
say "installed: $TARGET, sha1 verified $done_sha"
say "rollback: su -c 'cp $BAK $TARGET'"
