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
# Idle cost is dominated by wakeups: each loop iteration forks `[` and `sleep`.
# 10 s idle polling keeps request latency well under the 30 s radio cooldown
# while cutting idle wakeups 10x; a request is still bounded by the cooldown.
IDLE=${M6_BT_POLL_IDLE-10}
COOLDOWN=${M6_BT_POLL_COOLDOWN-30}
while :; do
    if [ -f "$req" ]; then
        scan; sleep "$COOLDOWN"       # Untrusted SD writers cannot spin the radio.
    else
        sleep "$IDLE"
    fi
done
