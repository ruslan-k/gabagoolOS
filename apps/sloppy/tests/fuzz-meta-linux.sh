#!/bin/bash
# Build and run the metadata fuzzer on a Linux host.
#
# run-meta-fuzz.sh assumes a working toolchain: clang, afconvert and a tree that
# configure can build. On this host none of that holds, and the fuzzer hung on
# each of them in turn, so the working recipe is kept here instead:
#   * configure fails on a missing SDL2 -> a stub sdl2-config is enough, the
#     fuzzer never calls SDL;
#   * the tree needs tag_table.{c,h} in BUILDDIR, which configure does not copy;
#   * gcc's ASan runtime is a broken linker script on this image, so the real
#     .so files are taken from the RPMs into a private dir (no rpm-ostree layer
#     and no reboot needed).
# Everything lands under $BUILD, nothing outside it is touched.
#
# usage: fuzz-meta-linux.sh [iters] [extra seed files...]
set -eu
ITERS=${1:-60}; [ $# -gt 0 ] && shift || true
REPO=$(cd "$(dirname "$0")/../../.." && pwd)
BUILD=${FUZZ_BUILD:-/tmp/meta-fuzz-build}
SAN="-fsanitize=address,undefined -fno-sanitize-recover=undefined -g"

mkdir -p "$BUILD/bin" "$BUILD/lib" "$BUILD/tree"

# 1. ASan/UBSan runtimes, if the system cannot link them itself
if ! echo 'int main(){return 0;}' | gcc $SAN -x c - -o "$BUILD/probe" 2>/dev/null; then
    for p in libasan libubsan; do
        [ -f "$BUILD/lib/$(ls "$BUILD/lib" 2>/dev/null | grep "^$p" | head -1)" ] && continue
        d="$BUILD/rpm"; mkdir -p "$d"; (cd "$d" && dnf download --releasever=45 "$p" >/dev/null 2>&1) || true
        for r in "$d"/$p-*x86_64.rpm; do [ -f "$r" ] && (cd "$d" && rpm2cpio "$r" | cpio -idmu --quiet 2>/dev/null) || true; done
        cp "$d"/usr/lib64/$p.so.* "$BUILD/lib/" 2>/dev/null || true
    done
    ( cd "$BUILD/lib" && for f in libasan.so.*.* libubsan.so.*.*; do
        ln -sf "$f" "$(echo "$f" | sed 's/\(\.[0-9]*\)\.[0-9]*$/\1/')"; done ) 2>/dev/null || true
fi
gcc $SAN -L"$BUILD/lib" -Wl,-rpath,"$BUILD/lib" -x c - -o "$BUILD/probe" <<<'int main(){return 0;}' || {
    echo "ASan runtime still unusable; install libasan/libubsan and reboot" >&2; exit 1; }

# 2. a tree configure accepts
printf '#!/bin/sh\n[ "$1" = --version ] && echo 2.0.0\n[ "$1" = --cflags ] && echo ""\n[ "$1" = --libs ] && echo ""\n[ "$1" = --static-libs ] && echo ""\nexit 0\n' > "$BUILD/bin/sdl2-config"
chmod +x "$BUILD/bin/sdl2-config"

B="$BUILD/tree"
[ -f "$B/Makefile" ] || ( cd "$B" && PATH="$BUILD/bin:$PATH" "$REPO/tools/configure" --target=hibyr1 --type=d >configure.log 2>&1 ) || {
    echo "configure failed, see $B/configure.log" >&2; exit 1; }
# configure writes neither of these into BUILDDIR
cp "$REPO/lib/skin_parser/tag_table.c" "$REPO/lib/skin_parser/tag_table.h" "$B/" 2>/dev/null || true
( cd "$B" && timeout 900 make -j8 >make.log 2>&1 ) || { echo "make failed, see $B/make.log" >&2; exit 1; }

# 3. the fuzzer itself, against the objects the tree just produced
gcc $SAN -O1 -w -fcommon -std=gnu99 -DROCKBOX -DMEMORYSIZE=12 -DHIBY_R1 -DTARGET_ID=124 \
    '-DTARGET_NAME="hibyr1"' -DAPPLICATION -D__PCTOOL__ -DDBTOOL -DDEBUG \
    -I"$B" -I"$B/lang" -I"$REPO/firmware/target/hosted/sdl/database" -I"$REPO/firmware/target/hosted/sdl" \
    -I"$REPO/firmware/target/hosted" -I"$REPO/lib/fixedpoint" -I"$REPO/apps/gui" \
    -I"$REPO/firmware/kernel/include" -I"$REPO/firmware/export" -I"$REPO/firmware/include" \
    -I"$REPO/apps" -I"$REPO/apps/recorder" -I"$REPO/lib/rbcodec" -I"$REPO/lib/rbcodec/metadata" \
    -I"$REPO/lib/rbcodec/dsp" -I"$REPO/tools/database" -I"$REPO/lib/skin_parser" \
    -I"$REPO/apps/sloppy" -I"$REPO/lib/lvgl" \
    -c "$REPO/apps/sloppy/tests/meta_fuzz.c" -o "$B/meta_fuzz.o"

objs=$(cd "$B" && find apps lib firmware -name '*.o' ! -name mutex.o ! -name main.o ! -name meta_fuzz.o \
        ! -path 'lib/fixedpoint/*' ! -path 'apps/plugins/*' | sed "s|^|$B/|")
gcc $SAN -fcommon -L"$BUILD/lib" -Wl,-rpath,"$BUILD/lib" -o "$B/meta-fuzz" \
    "$B/meta_fuzz.o" $objs "$B/lib/libfixedpoint.a" -lm

# 4. run it inside a scratch dir: the reader opens /fz.<ext> relative to cwd
SEEDS=$(ls "$REPO"/apps/sloppy/tests/meta/* 2>/dev/null || true)
[ $# -gt 0 ] && SEEDS="$SEEDS $*"
CARD="$BUILD/card"; rm -rf "$CARD"; mkdir -p "$CARD"
( cd "$CARD" && timeout 1500 "$B/meta-fuzz" "$ITERS" $SEEDS 2>&1 \
  | grep -vE '^(Read metadata|parsing)' )
echo "fuzz done: $ITERS mutants per seed, no sanitizer report above means clean"
