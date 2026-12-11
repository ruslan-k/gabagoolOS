#!/bin/sh
# "Set as wallpaper"'s maker with the real stb_image (art_wall_test.c):
# makes its test pictures, builds it with the current simulator's flags, runs it.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-wall.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/root/pics" "$work/root/.rockbox"
python3 - "$work/root/pics" <<'PY'
import struct, sys, zlib
d = sys.argv[1]
def png(name, w, h, px):
    raw = b''.join(b'\0' + bytes(c for x in range(w) for c in px(x, y)) for y in range(h))
    def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b) & 0xffffffff)
    open(f'{d}/{name}', 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                                    + chunk(b'IDAT', zlib.compress(raw, 1)) + chunk(b'IEND', b''))
png('wide.png', 1600, 900, lambda x, y: (230, 20, 20) if 530 <= x < 1070 else (20, 20, 230))
png('tall.png', 900, 3000, lambda x, y: (20, 230, 20) if 750 <= y < 2250 else (20, 20, 230))
png('small.png', 120, 90, lambda x, y: (30, 30, 30) if x < 60 else (220, 220, 220))
png('white.png', 400, 300, lambda x, y: (255, 255, 255))
open(f'{d}/notes.txt', 'w').write('not a picture\n')
PY
if command -v sips >/dev/null 2>&1; then
    sips -s format jpeg "$test_dir/../wallpapers/pillars.png" --out "$work/root/pics/photo.jpg" >/dev/null
elif command -v ffmpeg >/dev/null 2>&1; then
    ffmpeg -loglevel error -y -i "$test_dir/../wallpapers/pillars.png" "$work/root/pics/photo.jpg"
else
    echo "art test: SKIP (no sips or ffmpeg to make the JPEG)"
    exit 77
fi
. "$test_dir/art-test-flags.sh"
art_build "$test_dir/art_wall_test.c" "$work/art-wall-test" 2> "$work/build.log" \
    || { grep -E "error" "$work/build.log" | head -20; exit 1; }
"$work/art-wall-test" "$work/root"
