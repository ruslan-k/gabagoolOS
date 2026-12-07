#!/bin/sh
# The live tiles' covers made on a thread (art_scaled_test.c): builds it with
# the harness's include flags and runs it on an empty card folder. With
# ASAN=1, under AddressSanitizer.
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
# LVGL comes from the same build: the test links the objects the simulator
# already compiled, and says so plainly when they are not there yet.
lvobjs=$(find "$sim/lib/lvgl" -name '*.o' 2>/dev/null | tr '\n' ' ')
if [ -z "$lvobjs" ]; then
    echo "art test: SKIP (no LVGL objects in $sim; build the simulator there first)"
    exit 77
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-scaled.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/root/.rockbox"
san=""
[ "${ASAN:-0}" = 1 ] && san="-fsanitize=address -g"
eval "${CC:-gcc} $flags $san \"$test_dir/art_scaled_test.c\" -o \"$work/art-scaled-test\" $lvobjs" 2> "$work/build.log" || { tail -15 "$work/build.log"; exit 1; }
"$work/art-scaled-test" "$work/root"
