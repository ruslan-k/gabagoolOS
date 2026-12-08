#!/bin/sh
# Fixed compiler flags for the sloppy art tests, taken from the current
# simulator build, not from a saved compile-sloppy.log.  The tests include
# sloppy_art.c directly, so they need the same headers as the sim and LVGL's
# library for the few symbols the prune path calls.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
sim=${SIM_BUILD:-$repo/../sim-build}
cc=${CC:-cc}
[ -f "$sim/autoconf.h" ] && [ -f "$sim/lib/liblvgl.a" ] || {
    echo "art test: SKIP (no simulator build at $sim)"; exit 77; }

art_cflags="-std=gnu99 -DFIIO_M6_LINUX -DSIMULATOR -D_GNU_SOURCE
 -I$sim -I$repo/firmware/include -I$repo/firmware/kernel/include
 -I$repo/firmware/export -I$repo/firmware
 -I$repo/firmware/target/hosted/sdl -I$repo/firmware/target/hosted
 -I$repo/firmware/target/hosted/fiio/fiio_m6 -I$repo/firmware/target/hosted/fiio
 -I$repo/uisimulator/common -I$repo/apps -I$repo/apps/recorder -I$repo/apps/gui
 -I$repo/lib/skin_parser -I$repo/apps/sloppy -I$repo/lib/rbcodec/metadata
 -I$repo/lib/rbcodec -I$repo/lib/rbcodec/dsp -I$repo/lib/lvgl -I$sim/lib/lvgl
 -O1 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0"
art_libs="$repo/firmware/common/strlcpy.c $repo/firmware/common/strmemccpy.c $sim/lib/liblvgl.a -Wl,--allow-multiple-definition -lm"

art_build() {   # src out
    # shellcheck disable=SC2086
    $cc $art_cflags "$1" $art_libs -o "$2"
}
