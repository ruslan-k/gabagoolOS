#!/bin/sh
# The generated helper must be the parser currently in flac.c.
set -e
cd "$(dirname "$0")/../../.."
python3 - <<'PY'
import pathlib
src = pathlib.Path('lib/rbcodec/metadata/flac.c').read_text()
a = src.index('bool parse_flac_album_art(')
b = src.index('\n}\n', a) + 3
hdr = pathlib.Path('apps/sloppy/tests/flac_picture.inc').read_text().split('*/')[0] + '*/\n'
pathlib.Path('apps/sloppy/tests/flac_picture.inc').write_text(hdr + src[a:b])
PY
cc=${CC:-gcc}
$cc -Wall -Wextra -O2 -std=c99 -I apps/sloppy/tests \
    -o /tmp/flac_picture_test apps/sloppy/tests/flac_picture_test.c
/tmp/flac_picture_test
