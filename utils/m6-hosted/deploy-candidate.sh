#!/bin/bash
# Put a player on the device and prove the bytes that landed are the ones built.
#
#   utils/m6-hosted/deploy-candidate.sh <player-binary> <device-path> [serial]
#
# A push that reports success has silently left the old file in place here before,
# and a size/mtime match says nothing about contents.  The device has no
# sha256sum, so the launcher's own --sha answers instead.
set -u
[ $# -ge 2 ] || { echo "usage: $0 <player> <device-path> [serial]"; exit 2; }
src=$1 dest=$2 serial=${3:-0000048df47627d4}
adb() { command adb -s "$serial" "$@"; }
[ -f "$src" ] || { echo "no such file: $src"; exit 2; }

want=$(sha256sum "$src" | cut -d' ' -f1)
adb push "$src" /data/local/tmp/cand.new >/dev/null 2>&1 || { echo "push failed"; exit 1; }
adb shell "su -c 'cp /data/local/tmp/cand.new $dest && chmod 755 $dest'" >/dev/null 2>&1 \
    || { echo "copy to $dest failed"; exit 1; }

got=$(adb shell "su -c '/data/local/tmp/l6 --sha=$dest'" 2>/dev/null | awk '{print $1}')
if [ "$got" = "$want" ]; then
    echo "$want  $dest  DEVICE_VERIFIED"
    exit 0
fi
echo "MISMATCH: built $want, device has ${got:-nothing} at $dest"
exit 1
