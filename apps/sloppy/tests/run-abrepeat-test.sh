#!/bin/sh
# Rockbox's A-B repeat with the R1's config, and playback.c's hooks into it (abrepeat_test.c).
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
build=${SLOPPY_BUILD_SIM:-$repo/../build-support/build-sim}
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-abrepeat.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
# playback.c's hooks as they are, for the decoder that runs ahead of what is played
for f in ab_start_at_A_marker audio_codec_update_elapsed audio_codec_complete audio_pcmbuf_position_callback; do
  awk -v f="$f" '$0 ~ "^(static )?void " f "\\(" {on=1} on {print} on && /^}/ {exit}' "$repo/apps/playback.c"
done > "$work/pb_hooks.c"
[ "$(grep -c '^}' "$work/pb_hooks.c")" -eq 4 ] || { echo "abrepeat: could not find playback.c's hooks"; exit 1; }
${CC:-cc} -std=gnu99 -O2 -Wall -Wno-unused-function -DFILEFUNCTIONS_DECLARED -DDIRFUNCTIONS_DECLARED \
 -I"$repo/tests/abrepeat-config" -I"$build" -I"$repo/firmware/include" -I"$repo/firmware/export" -I"$repo/firmware/kernel/include" \
 -I"$repo/firmware/target/hosted/sdl" -I"$repo/firmware/target/hosted" -I"$repo/firmware/target/hosted/hiby/r1" \
 -I"$repo/firmware" -I"$repo/lib/rbcodec" -I"$repo/lib/rbcodec/dsp" -I"$repo/lib/rbcodec/metadata" \
 -I"$repo/apps" -I"$repo/apps/gui" -I"$repo/apps/recorder" -I"$repo/lib/skin_parser" -I"$repo/uisimulator/common" \
 -DHIBY_R1 -DPB_HOOKS="\"$work/pb_hooks.c\"" "$test_dir/abrepeat_test.c" -o "$work/abrepeat-test"
"$work/abrepeat-test"
