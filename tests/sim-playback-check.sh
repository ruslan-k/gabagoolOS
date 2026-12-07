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
    max=0; same=0; len=0; title=
    for _ in $(seq 1 20); do
        sleep 0.5
        n=$(j "/api/now")
        pos=$(echo "$n" | sed -n 's/.*"pos":\([0-9]*\).*/\1/p')
        [ "$len" = 0 ] && len=$(echo "$n" | sed -n 's/.*"len":\([0-9]*\).*/\1/p')
        title=$(echo "$n" | sed -n 's/.*"title":"\([^"]*\)".*/\1/p')
        if [ "$pos" = "$max" ]; then same=$((same+1)); else same=0; fi
        [ "$pos" -gt "$max" ] 2>/dev/null && max=$pos
        [ $same -ge 3 ] && break           # the end, or a stall: either way it stopped moving
    done
    # The player resets pos to 0 when a track ends, and a 0.5 s poll cannot see
    # the last sample, so the question is whether it got most of the way there.
    # No progress at all is the failure a broken codec produces.
    end=1
    [ "$max" = 0 ] && end=0
    [ "$len" -gt 0 ] && [ $((max * 100)) -lt $((len * 80)) ] && end=0
    [ "$len" = 0 ] && [ "$max" = 0 ] && end=2   # nothing to judge by
    printf 'id=%s %-12s pos=%sms len=%sms %s\n' "$id" "${title:-?}" "$max" "$len" \
        "$([ $end = 1 ] && echo PLAYED || { [ $end = 2 ] && echo UNKNOWN || echo NO_PROGRESS; })"
    [ $end = 0 ] && fail=1
    j "/api/cmd?c=pause" >/dev/null
done
exit $fail
