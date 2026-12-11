#!/bin/sh
# Album shuffle's control file: apps/playlist.c's playlist_reorder and
# playlist_reorder_step, the real code on a 10,000-song list in a real file
# (playlist_reorder_test.c), under UndefinedBehaviorSanitizer. It compiles
# with the UI harness's flags: run it from the folder above the checkout,
# beside build-support, as build-ui-tests.py is.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
support=${SUPPORT:-$(pwd)/build-support}
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-reorder.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
# the generated lang.h names its enum by the path it was built at
sed "s#^\#include \".*/lang_enum.h\"#\#include \"$support/build-sim/lang_enum.h\"#" "$support/build-sim/lang/lang.h" > "$work/lang.h"
flags=$(python3 - "$repo" "$support" <<'PY'
import shlex, sys
from pathlib import Path
repo, support = Path(sys.argv[1]), Path(sys.argv[2])
line = next(l for l in (support/'compile-sloppy.log').read_text().splitlines() if 'gcc-15 -I' in l)
a = shlex.split(line); a = a[1:a.index('-c')]
a = [x for x in a if x != '-Wimplicit-fallthrough=0' and not x.startswith('-I')]
a += ['-I' + str(support/'build-sim')]
a += ['-I' + str(repo/d) for d in ('firmware/include', 'firmware/kernel/include', 'firmware/export', 'firmware/asm',
      'firmware', 'firmware/drivers', 'firmware/target/hosted/sdl', 'firmware/target/hosted',
      'firmware/target/hosted/hiby/r1', 'uisimulator/common', 'uisimulator/sdl', 'apps', 'apps/recorder', 'apps/gui',
      'apps/hosted', 'lib/skin_parser', 'lib/tlsf/src', 'apps/sloppy', 'lib/rbcodec/metadata', 'lib/rbcodec',
      'lib/rbcodec/codecs', 'lib/rbcodec/dsp', 'lib/fixedpoint')]
print(' '.join(shlex.quote(x) for x in a))
PY
)
eval "clang $flags -I\"$work\" -I\"$support/build-sim/bitmaps\" -O1 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 -w -fsanitize=undefined \
 \"$test_dir/playlist_reorder_test.c\" \"$repo/firmware/common/pathfuncs.c\" \"$test_dir/playlist_reorder_stubs.c\" -o \"$work/playlist-reorder-test\""
"$work/playlist-reorder-test"
