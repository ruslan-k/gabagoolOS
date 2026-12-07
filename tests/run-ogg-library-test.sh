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
# 30 s of Vorbis: the last page header lands well before the final 260 bytes,
# which is the case the old reader got wrong.
ffmpeg -hide_banner -loglevel error -f lavfi -i "sine=frequency=554:duration=30" \
    -c:a libvorbis -y "$CARD/Music/long.ogg"
[ "$(wc -c < "$CARD/Music/long.ogg")" -gt 10000 ] || { echo "fixture too small"; exit 1; }

SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy "$SIM" --root "$CARD" >"$LOG" 2>&1 &
pid=$!

i=0
while [ "$i" -lt 40 ]; do
    if grep -q "usable=1 empty=0" "$LOG" 2>/dev/null; then break; fi
    kill -0 "$pid" 2>/dev/null || break
    i=$((i + 1)); sleep 1
done

if grep -q "usable=1 empty=0" "$LOG"; then
    echo "ogg-library-test: ok (long Ogg indexed; database not empty)"
    exit 0
fi

echo "ogg-library-test: FAILED, the database stayed empty"
grep -a "tc: NO_DB" "$LOG" | tail -2
exit 1
