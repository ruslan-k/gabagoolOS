#!/bin/sh
# Only one fixed, bounded H4 inquiry may be requested from the writable SD card.
# The helper takes no arguments: it writes its own constant snapshot path.
set -u
req=/run/m6-sd/.gabagoolos-m6/sloppy/m6-bt-scan.req
scan() {
    [ -f "$req" ] || return 2
    rm -f "$req" || return 3
    /usr/sbin/m6-bt-snapshot >/run/m6-bt-native.log 2>&1
}
if [ "${1:-}" = --once ]; then scan; exit $?; fi
[ "$#" -eq 0 ] || exit 2
while :; do
    if [ -f "$req" ]; then
        scan
        sleep 30                 # Untrusted SD writers cannot spin the radio.
    else
        sleep 1
    fi
done
