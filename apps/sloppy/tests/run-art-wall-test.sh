#!/bin/sh
# "Set as wallpaper"'s maker with the real stb_image (art_wall_test.c):
# makes its test pictures, builds it with the harness's include flags, runs it.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
# The flags come from the simulator's own Makefile: `make -n` prints the exact
# compile line for sloppy_art.c without running the compiler, so nothing here
# depends on a log left behind by an older checkout.
sim=${SIMBUILD:-$repo/../sim-host}
if [ ! -f "$sim/Makefile" ]; then
    echo "art test: SKIP (no configured simulator build in $sim; run tools/configure --target=fiiom6linux --type=s there)"
    exit 77
fi
# LVGL comes from the same build: the test links the objects the simulator
# already compiled, and says so plainly when they are not there yet.
lvobjs=$(find "$sim/lib/lvgl" -name '*.o' 2>/dev/null | tr '\n' ' ')
if [ -z "$lvobjs" ]; then
    echo "art test: SKIP (no LVGL objects in $sim; build the simulator there first)"
    exit 77
fi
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
flags=$(make -C "$sim" -n -W apps/sloppy/sloppy_art.c apps/sloppy/sloppy_art.o 2>/dev/null | python3 -c '
import re, shlex, sys
line = next((l for l in sys.stdin if re.search(r"gcc .*-I", l)), None)
if not line:
    sys.exit(1)
a = shlex.split(line); a = a[1:a.index("-c")]
a = [x for x in a if x not in ("-Wimplicit-fallthrough=0", "-Wno-incompatible-function-pointer-types")]
a += ["-O1", "-U_FORTIFY_SOURCE", "-D_FORTIFY_SOURCE=0", "-D_GNU_SOURCE", "-Wno-unused-parameter"]
print(shlex.join(a))
') || { echo "art test: SKIP (the simulator build did not say how it compiles)"; exit 77; }
eval "${CC:-gcc} $flags \"$test_dir/art_wall_test.c\" -o \"$work/art-wall-test\" $lvobjs" 2> "$work/build.log" || { tail -15 "$work/build.log"; exit 1; }
"$work/art-wall-test" "$work/root"
