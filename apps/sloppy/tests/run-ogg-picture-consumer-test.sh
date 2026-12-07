#!/bin/bash
# The consumer's extraction (stb_ogg_picture and what it sits on) run against
# real files from the tag reader, for every base64 alignment the picture's
# start can land on.
#
# stb_ogg_picture() is copied out of sloppy_art.c rather than reimplemented:
# a test that re-derived it would agree with itself and with nothing else.
set -u
cd "$(dirname "$0")/../../.."
test_dir=apps/sloppy/tests
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# sloppy_art.c, lines around stb_b64 through stb_ogg_picture
python3 - apps/sloppy/sloppy_art.c "$tmp/sloppy_consumer.inc" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
a = src.index("static int stb_b64(int c)")
b = src.index("static bool stb_start(")
pathlib.Path(sys.argv[2]).write_text(src[a:b])
PY

CROSS=/tmp/vorbis-cross.ogg
PIC=/tmp/vorbis-consumer.jpg
BASE=/tmp/vorbis-consumer-big.jpg
[ -f "$CROSS" ] || { echo "FAIL: $CROSS is missing (run-vorbis-cross-page-test.sh makes it)"; exit 1; }
[ -f "$PIC" ] || ffmpeg -hide_banner -loglevel error -f lavfi -i \
    "testsrc=size=32x32:rate=1:duration=1" -frames:v 1 -q:v 30 -y "$PIC"
[ -f "$BASE" ] || ffmpeg -hide_banner -loglevel error -f lavfi -i \
    "testsrc=size=160x120:rate=1:duration=1" -frames:v 1 -q:v 2 -y "$BASE"

fail=0
# The picture starts 38 + description bytes into the block, so a description
# of 0, 1 or 2 characters walks the start through all three residues mod 3 --
# which is the alignment the base64 start depends on.  Trimming the JPEG does
# not: it moves the end, not the start.
python3 - "$BASE" "$tmp" <<'PY'
import pathlib, subprocess, sys
base, tmp = sys.argv[1], sys.argv[2]
src = pathlib.Path(base).read_bytes()
end = src.rfind(b"\xff\xd9")
full = src[:end + 2]
pathlib.Path("%s/want.jpg" % tmp).write_bytes(full)
for desc in (0, 1, 2):
    subprocess.run([sys.executable, "apps/sloppy/tests/ogg_picture_fixture.py",
                    "/tmp/vorbis-cross.ogg", "%s/pic%d.ogg" % (tmp, desc),
                    "--jpeg", "%s/want.jpg" % tmp, "--pages", "3",
                    "--desc", str(desc)],
                   check=True, stdout=subprocess.DEVNULL)
    print("fixture desc %d: picture starts at %d (mod 3 = %d)"
          % (desc, 38 + desc, (38 + desc) % 3))
PY

# the tag reader, to get pos/size exactly as the player would
"${CC:-gcc}" -O1 -std=gnu99 -Wno-sign-compare -Wno-pointer-sign \
    -I "$test_dir" -o "$tmp/tags" "$test_dir/vorbis_cross_page_test.c" || exit 1

for desc in 0 1 2; do
    printf "residue %d: " "$desc"
    read -r pos size < <(VORBIS_PIC="$tmp/pic$desc.ogg" "$tmp/tags" "$CROSS" 2>/dev/null |
                         sed -n 's/.*albumart pos \([0-9]*\) size \([0-9]*\).*/\1 \2/p' | head -1)
    if [ -z "${pos:-}" ]; then echo "FAIL: the tag reader announced no cover"; fail=1; continue; fi
    "${CC:-gcc}" -O1 -std=gnu99 -Wno-sign-compare -Wno-pointer-sign \
        -I "$tmp" -o "$tmp/consumer" "$test_dir/ogg_picture_consumer_test.c" || exit 1
    if "$tmp/consumer" "$tmp/pic$desc.ogg" "$tmp/want.jpg" "$pos" "$size"; then
        :
    else
        echo "FAIL: the consumer did not recover the picture (pos $pos size $size)"; fail=1
    fi
done

exit $fail
