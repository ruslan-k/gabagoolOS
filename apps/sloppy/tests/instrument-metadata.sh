#!/bin/bash
# Build lib/rbcodec/metadata/*.c WITH sanitizers. The make build ignores
# EXTRA_CFLAGS/CFLAGS overrides here, so the compile line is spelled out;
# without this the readers are uninstrumented and ASan only sees raw SIGSEGVs.
set -u
REPO=/home/ruslan/m6-build/gabagoolos/port-active
BUILD=${BUILD:-/tmp/dbuild}
OUT=${1:-/tmp/insmeta}; mkdir -p "$OUT"
ok=0; bad=0
for src in "$REPO"/lib/rbcodec/metadata/*.c; do
    o="$OUT/$(basename "${src%.c}").o"
    if gcc -O1 -w -fcommon -std=gnu99 -fsanitize=address,undefined \
        -fno-sanitize-recover=undefined -g \
        -DROCKBOX -DMEMORYSIZE=12 -DHIBY_R1 -DTARGET_ID=124 -DAPPLICATION \
        -D__PCTOOL__ -DDBTOOL -DDEBUG \
        -I"$BUILD" -I"$BUILD/lang" \
        -I"$REPO/firmware/export" -I"$REPO/firmware/include" \
        -I"$REPO/firmware/kernel/include" -I"$REPO/firmware/target/hosted" \
        -I"$REPO/firmware/target/hosted/sdl" -I"$REPO/apps" \
        -I"$REPO/lib/rbcodec" -I"$REPO/lib/rbcodec/metadata" \
        -I"$REPO/lib/rbcodec/dsp" -I"$REPO/lib/fixedpoint" -I"$REPO/apps/gui" -I"$REPO/apps/recorder" \
        -c "$src" -o "$o" 2>/dev/null; then
        ok=$((ok+1)); else bad=$((bad+1)); echo "FAIL $(basename "$src")"; fi
done
echo "instrumented: $ok ok, $bad failed"
