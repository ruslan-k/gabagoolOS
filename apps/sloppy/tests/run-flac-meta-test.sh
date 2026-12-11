#!/bin/sh
# get_flac_metadata()'s block walk, compiled on the host from the real file.
set -e
cd "$(dirname "$0")/../../.."
python3 - <<'PY'
import pathlib
src = pathlib.Path('lib/rbcodec/metadata/flac.c').read_text()
assert 'bool get_flac_metadata(' in src
a = src.index('bool parse_flac_album_art(')
end = src.index('\n}\n', src.index('bool get_flac_metadata(')) + 3
# the HAVE_ALBUMART marker sits between the two: take it out of the fragment
seg = src[a:end].replace('#endif /* HAVE_ALBUMART */', '')
pathlib.Path('apps/sloppy/tests/flac_meta.inc').write_text(
    '/* Generated from lib/rbcodec/metadata/flac.c; not built into the player. */\n'
    + seg)
PY
cc=${CC:-gcc}
$cc -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -O1 -DSIMULATOR -std=gnu99 -I apps/sloppy/tests \
    -o /tmp/flac_meta_test apps/sloppy/tests/flac_meta_test.c
/tmp/flac_meta_test
