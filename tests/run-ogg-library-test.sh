#!/bin/sh
# An Ogg whose last page header sits far from the end of the file must still
# reach the library. The reader used to look for "OggS" only in the last
# MAX_PATH (260) bytes, so every real file failed the serial check and was
# dropped (found on the M6, 2026-12-07).
#
# Runs the simulator, not a stub: same parser, same library, same log line.
# exit 0 = the file was indexed, 1 = it was not, 77 = nothing to test with.
set -e
cd "$(dirname "$0")/.."

SIM=${SIM:-../sim-build/rockboxui}
[ -x "$SIM" ] || { echo "ogg-library-test: no simulator build, skipping"; exit 77; }

CARD=$(mktemp -d)
LOG=$(mktemp)
trap 'kill "$pid" 2>/dev/null || true; sleep 1; rm -rf "$CARD" 2>/dev/null || true; rm -f "$LOG"' EXIT INT TERM

mkdir -p "$CARD/Music"
# Two fixtures.  30 s of Vorbis puts the last page header well before the final
# 260 bytes, the case the old reader got wrong.  The second copy gets 128 bytes
# of trailing junk that opens with "OggS": a page header there is structurally
# plausible but does not end at EOF, so the scanner must fall back to the real
# last page instead of trusting the newest hit.
ffmpeg -hide_banner -loglevel error -f lavfi -i "sine=frequency=554:duration=30" \
    -c:a libvorbis -y "$CARD/Music/long.ogg"
[ "$(wc -c < "$CARD/Music/long.ogg")" -gt 10000 ] || { echo "fixture too small"; exit 1; }
python3 - "$CARD/Music/long.ogg" "$CARD/Music/tail-junk.ogg" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
open(sys.argv[2], 'wb').write(d + b'OggS' + b'\x00' * 20 + b'\x01' + b'\x10' + b'\x00' * 99)
PY

SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy "$SIM" --root "$CARD" >"$LOG" 2>&1 &
pid=$!

i=0
while [ "$i" -lt 40 ]; do
    if grep -q "usable=1 empty=0" "$LOG" 2>/dev/null && grep -q "Read metadata for /Music/tail-junk.ogg" "$LOG" 2>/dev/null; then break; fi
    kill -0 "$pid" 2>/dev/null || break
    i=$((i + 1)); sleep 1
done

# usable/empty are flags, not counts: the flag alone cannot tell one indexed
# file from two, so the log must also name both fixtures.
if grep -q "usable=1 empty=0" "$LOG" && \
   [ "$(grep -a "Read metadata for /Music/" "$LOG" | sort -u | wc -l)" -eq 2 ]; then
    echo "ogg-library-test: ok (long Ogg and Ogg with trailing junk both indexed)"
    exit 0
fi

echo "ogg-library-test: FAILED, expected usable=1 empty=0 and both fixtures read"
grep -a "tc: NO_DB" "$LOG" | tail -2
exit 1
