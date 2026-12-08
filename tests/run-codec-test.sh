#!/bin/sh
# Host check of the M6 codec/volume path: 0 % must reach PCM_MUTE_LEVEL,
# the clamp must be the codec's own -74..0 dB, and unmute must restore it.
set -eu
cd "$(dirname "$0")/.."
BUILD=${M6_BUILD:-../m6-arm-g1}
[ -f "$BUILD/autoconf.h" ] || BUILD=../sim-build
[ -f "$BUILD/autoconf.h" ] || { echo "codec-test: no build config, skip"; exit 77; }
bin=$(mktemp "${TMPDIR:-/tmp}/codec-test.XXXXXX")
trap 'rm -f "$bin"' EXIT
${CC:-cc} -DFIIO_M6_LINUX -DAPPLICATION -I"$BUILD" \
    -Ifirmware/export -Ifirmware/target/hosted \
    -Ifirmware/target/hosted/fiio/fiio_m6 \
    firmware/target/hosted/fiio/fiio_m6/audiohw-m6.c \
    firmware/target/hosted/fiio/fiio_m6/tests/codec_test.c -o "$bin"
"$bin"
echo "codec-test: ok (mute at -74 dB, clamp, restore)"
