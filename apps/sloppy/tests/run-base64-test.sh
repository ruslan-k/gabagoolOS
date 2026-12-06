#!/bin/sh
# base64_decode() and the FLAC picture parser, against the code in the tree.
set -e
cd "$(dirname "$0")/../../.."
python3 - <<'PY'
import pathlib
src = pathlib.Path('lib/rbcodec/metadata/vorbis.c').read_text()
a = src.index('size_t base64_decode(')
b = src.index('\n}\n', a) + 3
pathlib.Path('apps/sloppy/tests/base64_decode.inc').write_text(
    '/* Generated from lib/rbcodec/metadata/vorbis.c; not built into the player. */\n'
    + src[a:b])
PY
cc=${CC:-gcc}
$cc -Wall -Wextra -O2 -std=c99 -I apps/sloppy/tests \
    -o /tmp/base64_decode_test apps/sloppy/tests/base64_decode_test.c
/tmp/base64_decode_test
