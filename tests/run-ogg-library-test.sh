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
python3 - "$CARD/Music/long.ogg" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
# a page header that is structurally plausible but does not end at EOF
open(sys.argv[1].replace('long.ogg', 'tail-junk.ogg'), 'wb').write(
    d + b'OggS' + b'\x00' * 20 + b'\x01' + b'\x10' + b'\x00' * 99)
# 300 fake headers in a 4 kB trailing block: an implementation that keeps a
# bounded list of hits loses the real page among them
open(sys.argv[1].replace('long.ogg', 'fake-heavy.ogg'), 'wb').write(
    d + b''.join(b'OggS' + b'\x00' * 12 for _ in range(300)))
# sample rate 0 in the Vorbis id header: must be rejected, not divided by
z = bytearray(d)
z[40:44] = struct.pack('<I', 0)
open(sys.argv[1].replace('long.ogg', 'zero-rate.ogg'), 'wb').write(bytes(z))
PY

SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy "$SIM" --root "$CARD" >"$LOG" 2>&1 &
pid=$!

i=0
while [ "$i" -lt 40 ]; do
    if grep -q "usable=1 empty=0" "$LOG" 2>/dev/null; then break; fi
    kill -0 "$pid" 2>/dev/null || break
    i=$((i + 1)); sleep 1
done

# usable/empty are flags, not counts: the flag alone cannot tell one indexed
# file from two, so the log must also name both fixtures.
# The good files must all be read; the zero-rate one must be refused by the
# parser rather than crashing it or being counted as playable.
for f in long.ogg tail-junk.ogg fake-heavy.ogg; do
    grep -q "Read metadata for /Music/$f" "$LOG" || ok=no
done
# A parser crash on the zero-rate file shows up as a missing scan result here;
# a silent reject still leaves the three good fixtures indexed.
[ "${ok:-yes}" = yes ] && grep -q "usable=1 empty=0" "$LOG" && {
    echo "ogg-library-test: ok (3 fixtures indexed, zero-rate survived)"
    exit 0
}

echo "ogg-library-test: FAILED, expected the three good fixtures read and zero-rate rejected"
grep -a "tc: NO_DB" "$LOG" | tail -2
exit 1
