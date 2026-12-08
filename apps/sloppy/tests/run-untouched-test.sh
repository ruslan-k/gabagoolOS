#!/bin/sh
# Untouched (untouched_dsp_test.c): the real DSP core, sample input and
# output, PGA, EQ, channel stage and resampler, held back by
# dsp_set_untouched(); 16-bit bit for bit, 24-bit rounded, a clean release.
# (The DSP shifts negative samples left, as Rockbox does: not reported.)
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
build=${SLOPPY_BUILD_SIM:-$repo/../build-support/build-sim}
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-untouched.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
inc="-I$build -I$repo/firmware/include -I$repo/firmware/export -I$repo/firmware/kernel/include \
 -I$repo/firmware/target/hosted/sdl -I$repo/firmware/target/hosted -I$repo/firmware/target/hosted/hiby/r1 \
 -I$repo/firmware -I$repo/lib/rbcodec -I$repo/lib/rbcodec/dsp -I$repo/lib/rbcodec/metadata -I$repo/lib/fixedpoint \
 -I$repo/apps -I$repo/uisimulator/common -DHIBY_R1 -DDEBUG"
dsp=$repo/lib/rbcodec/dsp
${CC:-cc} -std=gnu99 -O1 -g -Wall -Wno-unused-function -fsanitize=address,undefined -fno-sanitize=shift-base $inc "$test_dir/untouched_dsp_test.c" \
    "$dsp/dsp_core.c" "$dsp/dsp_sample_io.c" "$dsp/dsp_sample_input.c" "$dsp/dsp_sample_output.c" "$dsp/dsp_misc.c" \
    "$dsp/pga.c" "$dsp/eq.c" "$dsp/dsp_filter.c" "$dsp/channel_mode.c" "$dsp/resample.c" \
    "$repo/lib/fixedpoint/fixedpoint.c" -lm -o "$work/untouched-test"
"$work/untouched-test"
