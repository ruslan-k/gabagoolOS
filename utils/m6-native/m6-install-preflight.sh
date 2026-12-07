#!/bin/sh
# m6-install-preflight.sh --device SERIAL [--dry-run]
#
# Read-only checks before anything is written to a stock FiiO M6.  Every check
# fails closed: one FAIL line stops the install.  It never writes to the device
# and never picks a device for you - the serial is required.
set -u
ADB=${ADB:-adb}
DRY=0
UPD=0
SERIAL=""

while [ $# -gt 0 ]; do
    case $1 in
        --device) SERIAL=${2:-}; shift 2 ;;
        --device=*) SERIAL=${1#--device=}; shift ;;
        --dry-run) DRY=1; shift ;;
        --updating) UPD=1; shift ;;
        *) echo "usage: $0 --device SERIAL [--dry-run] [--updating]" >&2; exit 2 ;;
    esac
done

[ -n "$SERIAL" ] || { echo "FAIL: --device SERIAL is required (see 'adb devices')" >&2; exit 2; }

sh_() { $ADB -s "$SERIAL" shell "$1" 2>/dev/null | tr -d '\r'; }
su_() { $ADB -s "$SERIAL" shell "su -c '$1'" 2>/dev/null | tr -d '\r'; }

fail=0
ok()   { echo "ok    $*"; }
bad()  { echo "FAIL  $*"; fail=$((fail + 1)); }

if [ "$DRY" = 1 ]; then
    echo "dry-run: would check model, root, prepared root, flags, rollback, battery, space on $SERIAL"
    exit 0
fi

state=$($ADB -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')
[ "$state" = device ] && ok "device $SERIAL is in adb state" || bad "device $SERIAL is not in adb state ($state)"

model=$(sh_ 'getprop ro.product.model')
[ "$model" = "FiiO M6" ] && ok "model is FiiO M6" || bad "model is '$model', expected 'FiiO M6'"

dev=$(sh_ 'getprop ro.product.device')
[ "$dev" = "smdk7270" ] && ok "board is smdk7270" || bad "board is '$dev', expected 'smdk7270'"

uid=$(su_ 'id -u')
[ "$uid" = 0 ] && ok "root shell works" || bad "no root shell (id -u -> '$uid')"

prep=$(su_ 'R=/cache/compasos/root; test -f $R/.m6-seed && test -x $R/sbin/init && test -x $R/usr/sbin/m6-gaba-launch && test -x $R/etc/m6-gabagool.sh && test -f $R/etc/inittab && echo PREPARED')
[ "$prep" = PREPARED ] && ok "prepared internal root is present" || bad "internal root is not the prepared one"

flags=$(su_ 'R=/cache/compasos/root; test -e $R/etc/m6-gabagool-default && echo DEFAULT || { test ! -e $R/etc/m6-gabagool-default && test ! -e /cache/compasos/boot-once && echo CLEAR; }')
case $flags in
    CLEAR) ok "no default or one-shot marker is armed" ;;
    DEFAULT) [ "$UPD" = 1 ] && ok "default marker set: updating an installed unit" \
                                || bad "a boot marker is already set; the device is not in the expected state" ;;
    *) bad "boot marker state is unclear ('$flags')" ;;
esac

roll=$(su_ 'for d in /sdcard /storage/*/; do test -f "$d/M6-P28-ROLLBACK-20261205.zip" && echo "$d" && break; done')
[ -n "$roll" ] && ok "rollback zip is on the card ($roll)" || bad "M6-P28-ROLLBACK-20261205.zip is not on the card: copy it before any write"

level=$(sh_ 'dumpsys battery' | sed -n 's/^  level: //p')
# The Android battery service is absent when the unit is booted into Linux, but
# the driver node is there either way.
[ -n "$level" ] || level=$(su_ 'cat /sys/class/power_supply/battery/capacity')
[ -n "$level" ] && [ "$level" -ge 50 ] 2>/dev/null && ok "battery ${level}%" || bad "battery level '$level' is below 50% or unknown"

free=$(su_ 'df -k /cache' | sed -n 2p | tr -s ' ' | cut -d' ' -f4)
[ -n "$free" ] && [ "$free" -ge 102400 ] 2>/dev/null && ok "cache has $((free / 1024)) MiB free" || bad "cache free space '$free' KiB is below 100 MiB"

if [ "$fail" = 0 ]; then
    echo "PREFLIGHT OK: $SERIAL is a prepared M6 in a writable state (nothing was written)"
    exit 0
fi
echo "PREFLIGHT FAILED: $fail check(s); do not write anything" >&2
exit 1
