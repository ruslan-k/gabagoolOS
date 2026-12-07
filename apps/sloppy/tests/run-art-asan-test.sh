#!/bin/bash
# The picture parsers get one pass under ASan/UBSan.
#
# The parser tests run under the plain compiler; sanitising them by wrapping
# their runners does not work, because they build their own command lines. This
# compiles the same fixtures with the sanitizer in the flags instead.
set -u
cd "$(dirname "$0")/../../.."
t=apps/sloppy/tests
. "$t/sanflags.sh"
san=$(san_link_dir)
[ -n "$san" ] || { echo "skip: no sanitizer runtime for this host"; exit 77; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

python3 - "$t/flac_picture.inc" <<'PY'
import pathlib, sys
src = pathlib.Path('lib/rbcodec/metadata/flac.c').read_text()
a = src.index('bool parse_flac_album_art(')
b = src.index('\n}\n', a) + 3
p = pathlib.Path(sys.argv[1])
hdr = p.read_text().split('*/')[0] + '*/\n'
p.write_text(hdr + src[a:b])
PY

gcc -std=c99 -g -fsanitize=address,undefined -fno-omit-frame-pointer \
    $san -I "$t" -o "$tmp/flac" "$t/flac_picture_test.c" 2>&1 | head -5
[ -x "$tmp/flac" ] || { echo "FAIL: flac parser did not build"; exit 1; }
printf '%-14s ' flac; "$tmp/flac" >"$tmp/o" 2>&1 && echo ok || { echo FAIL; tail -4 "$tmp/o"; exit 1; }

ASAN_OPTIONS=detect_leaks=1 "$tmp/flac" >/dev/null 2>"$tmp/e"
if grep -qE "ERROR: (Address|Leak)Sanitizer|runtime error:" "$tmp/e"; then
    echo "FAIL: sanitizer report"; head -5 "$tmp/e"; exit 1
fi
echo "clean"
