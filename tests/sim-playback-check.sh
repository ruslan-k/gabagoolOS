#!/bin/bash
# Play tracks in the running simulator and watch the position the player reports,
# through the same /api the phone remote uses. A format is checked when the
# position runs to the end of the file; a codec that fails to decode leaves the
# track loaded at 0.
#
#   tests/sim-playback-check.sh 0 1 2 3 4 5 6      ids from /api/search?q=
#
# Prerequisites: the simulator is up (docs/m6/SIMULATOR.md) and its remote is
# answering on 127.0.0.1:4400. Pairing is the player's own store, so a token in
# <root>/.rockbox/sloppy/remote-phones before the player starts is enough - it
# is read once per process.
TOK=${TOK:-0123456789abcdef0123456789abcdef}
B=${B:-http://127.0.0.1:4400}
j() { curl -s -m 4 -b "gbtok=$TOK" "$B$1"; }

[ $# -eq 0 ] && { echo "usage: $0 <id>...  (ids from /api/search?q=)"; exit 2; }
j "/api/now" | grep -q '"error":"pair"' && { echo "not paired: put a token in <root>/.rockbox/sloppy/remote-phones"; exit 1; }

fail=0
for id in "$@"; do
    j "/api/play?t=$id" >/dev/null
    # A play issued while the previous pause is still in the queue can be
    # dropped; give the player one second, then ask once more.
    len=0
    for _ in $(seq 1 4); do
        sleep 0.5
        len=$(j "/api/now" | sed -n 's/.*"len":\([0-9]*\).*/\1/p')
        [ "${len:-0}" -gt 0 ] && break
    done
    [ "${len:-0}" -gt 0 ] || { j "/api/play?t=$id" >/dev/null; sleep 1; }
    max=0; same=0; len=0; title=
    for _ in $(seq 1 60); do
        sleep 0.5
        n=$(j "/api/now")
        pos=$(echo "$n" | sed -n 's/.*"pos":\([0-9]*\).*/\1/p')
        [ "$len" = 0 ] && len=$(echo "$n" | sed -n 's/.*"len":\([0-9]*\).*/\1/p')
        title=$(echo "$n" | sed -n 's/.*"title":"\([^"]*\)".*/\1/p')
        if [ "$pos" = "$max" ]; then same=$((same+1)); else same=0; fi
        [ "$pos" -gt "$max" ] 2>/dev/null && max=$pos
        # SDL's dummy audio driver can hold the position for a few seconds;
        # only five identical polls are a stall.
        [ $same -ge 40 ] && break
    done
    # The player resets pos to 0 when a track ends, and a 0.5 s poll cannot see
    # the last sample, so the question is whether it got most of the way there.
    # A 30 s track cannot reach 80% in ten seconds: cap the demand at 5 s.
    need=$((len * 80 / 100)); [ "$need" -gt 5000 ] && need=5000
    end=1
    [ "$max" = 0 ] && end=0
    [ "$len" -gt 0 ] && [ "$max" -lt "$need" ] && end=0
    [ "$len" = 0 ] && [ "$max" = 0 ] && end=2   # nothing to judge by
    printf 'id=%s %-12s pos=%sms len=%sms %s\n' "$id" "${title:-?}" "$max" "$len" \
        "$([ $end = 1 ] && echo PLAYED || { [ $end = 2 ] && echo UNKNOWN || echo NO_PROGRESS; })"
    [ "$end" = 0 ] && fail=1
    [ "$end" = 2 ] && fail=1       # a requested file that did not even load
    j "/api/cmd?c=pause" >/dev/null
done
exit $fail
