#!/bin/bash
# The playback decoders (lib/rbcodec/codecs) against damaged files, under
# ASan and UBSan: Rockbox's own warble player is built for the R1's config
# with a stand-in SDL, then plays the files in decode/ that once crashed or
# hung a codec, and each file given, damaged the same way each run.
# A hang is a play that has not finished in 10 s. Each file plays from its
# start and from its middle, and a division by zero fails it.
#
#   run-decode-fuzz.sh [-n mutants a file] [file ...]      default 1000
set -eu
n=1000
[ "${1:-}" = -n ] && { n=$2; shift 2; }
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-decode.XXXXXX")
[ -n "${KEEP_WORK:-}" ] || trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/bin" "$work/build" "$work/stub" "$work/runs"
# Xcode's ASan runtime: the Command Line Tools' hangs before main on macOS 27
[ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
unset SDKROOT || true
# Linux: no SDK, no clang. gcc carries the same sanitizers.
if command -v xcrun >/dev/null 2>&1; then sdk=$(xcrun --show-sdk-path); CC_=clang; else sdk=; CC_=${CC:-gcc}; fi
CC_ABS=$(command -v "$CC_" || echo "$CC_")
cat > "$work/bin/gcc" <<EOF
#!/bin/bash
[ "\$1" = --version ] && { echo "gcc (clang) 15.0"; exit 0; }
a=(); for x in "\$@"; do [ "\$x" = -lasan ] || a+=("\$x"); done
exec "$CC_ABS" ${sdk:+-isysroot "$sdk"} -w "\${a[@]}"
EOF
cat > "$work/bin/cpp" <<EOS
#!/bin/sh
exec "$work/bin/gcc" -E "\$@"
EOS
# configure uses objcopy to copy the compiler's dumpmachine output; a plain
# copy of the last two arguments is all that is needed here.
cat > "$work/bin/objcopy" <<'EOS'
#!/bin/sh
eval last="\${$#}"
eval prev="\${$(($#-1))}"
[ "$last" = "$prev" ] || cp "$prev" "$last"
EOS
printf '#!/bin/sh\ncase "$1" in --cflags) echo "-I%s/stub";; --version) echo 2.0.99;; esac\n' "$work" > "$work/bin/sdl-config"
ln -s sdl-config "$work/bin/sdl2-config"
ln -s gcc "$work/bin/gcc-15"; ln -s cpp "$work/bin/cpp-15"
for t in gcc-ar gcc-ar-15; do printf "%s\n" "#!/bin/sh" "exec ar \"\$@\"" > "$work/bin/$t"; done
chmod +x "$work/bin/"*
# warble writes to a file here: SDL's audio is never opened
cat > "$work/stub/SDL.h" <<'EOF'
#include <stdlib.h>
#include <stdint.h>
typedef struct SDL_sem SDL_sem;
typedef uint16_t Uint16; typedef uint8_t Uint8; typedef uint32_t Uint32;
typedef struct { int freq; Uint16 format; Uint8 channels, silence; Uint16 samples, padding; Uint32 size;
                 void (*callback)(void *, Uint8 *, int); void *userdata; } SDL_AudioSpec;
#define SDL_INIT_AUDIO 0x10
#define AUDIO_S16SYS 0x8010
static inline int SDL_Init(int f) { (void)f; return -1; }
static inline const char *SDL_GetError(void) { return "no SDL"; }
static inline SDL_sem *SDL_CreateSemaphore(int v) { (void)v; abort(); }
static inline int SDL_SemPost(SDL_sem *s) { (void)s; abort(); }
static inline int SDL_SemWait(SDL_sem *s) { (void)s; abort(); }
static inline void SDL_DestroySemaphore(SDL_sem *s) { (void)s; }
static inline int SDL_OpenAudio(SDL_AudioSpec *a, SDL_AudioSpec *b) { (void)a; (void)b; return -1; }
static inline void SDL_PauseAudio(int p) { (void)p; }
static inline void SDL_CloseAudio(void) {}
static inline void SDL_Quit(void) {}
static inline void SDL_LockAudio(void) {}
static inline void SDL_UnlockAudio(void) {}
static inline void SDL_Delay(Uint32 ms) { (void)ms; }
EOF
# macOS-only: <libkern/OSByteOrder.h> has no Linux counterpart, and the system
# glibc <endian.h> already defines htobe*/le*toh. A stub named endian.h would
# shadow the real header (stub/ is searched first) and include itself.
if [ -n "$sdk" ]; then
cat > "$work/stub/endian.h" <<'EOF'
#if defined(__APPLE__)
#include <machine/endian.h>
#include <libkern/OSByteOrder.h>
#else
/* Linux: glibc's endian.h has the htobe* macros; OSByteOrder.h does not exist.
   Including <endian.h> here would recurse into this very file (it shadows the
   system header), which is what "nested depth 200" was. */
#include <endian.h>
#endif
#define htobe16(x) OSSwapHostToBigInt16(x)
#define htole16(x) OSSwapHostToLittleInt16(x)
#define be16toh(x) OSSwapBigToHostInt16(x)
#define le16toh(x) OSSwapLittleToHostInt16(x)
#define htobe32(x) OSSwapHostToBigInt32(x)
#define htole32(x) OSSwapHostToLittleInt32(x)
#define be32toh(x) OSSwapBigToHostInt32(x)
#define le32toh(x) OSSwapLittleToHostInt32(x)
#define htobe64(x) OSSwapHostToBigInt64(x)
#define htole64(x) OSSwapHostToLittleInt64(x)
#define be64toh(x) OSSwapBigToHostInt64(x)
#define le64toh(x) OSSwapLittleToHostInt64(x)
EOF
fi
printf '#define bswap_16(x) __builtin_bswap16(x)\n#define bswap_32(x) __builtin_bswap32(x)\n#define bswap_64(x) __builtin_bswap64(x)\n' > "$work/stub/byteswap.h"
printf '#include <stdio.h>\n#include <stdlib.h>\nvoid __assert(const char *f, int l, const char *e) { fprintf(stderr, "ROCKBOX ASSERT: %%s:%%d: %%s\\n", f, l, e); abort(); }\n' > "$work/stub/assert.c"
$CC_ -c "$work/stub/assert.c" -o "$work/stub/assert.o" && ar rc "$work/stub/libassertshim.a" "$work/stub/assert.o"
export PATH="$work/bin:$PATH"
B="$work/build"
san="-fsanitize=address,undefined -fno-sanitize-recover=address"
# configure insists on sdl2-config even though warble links the stub below;
# without this it silently stops after "Using UBSan" and make has nothing to do.
[ -x "$work/bin/sdl2-config" ] || { echo "stub sdl2-config missing"; exit 1; }
(cd "$B" && CC=gcc "$repo/tools/configure" --target=hibyr1 --type=w --with-address-sanitizer --with-ubsan >configure.log 2>&1) || {
    echo "configure failed:"; tail -5 "$B/configure.log"; exit 1; }
[ -f "$B/Makefile" ] || { echo "configure produced no Makefile"; tail -8 "$B/configure.log"; exit 1; }
# On this host /usr/lib/gcc/*/libasan.so is a 38-byte linker script naming
# /usr/lib64/libasan.so.8.0.0, which does not exist (composefs /usr is read-only,
# so rpm-ostree cannot provide it without a reboot). Point the scripts at the
# real objects extracted from the RPM and add that dir to the search path.
SANLIB=${SANLIB:-/tmp/asanlib}
if [ -z "$sdk" ] && [ ! -e /usr/lib64/libasan.so.8.0.0 ] && [ -d "$SANLIB" ]; then
    wraplib="$work/sanlib"; mkdir -p "$wraplib"
    printf 'INPUT(%s/libasan.so.8.0.0)\n' "$SANLIB" > "$wraplib/libasan.so"
    printf 'INPUT(%s/libubsan.so.1.0.0)\n' "$SANLIB" > "$wraplib/libubsan.so"
    san="$san -L$wraplib -Wl,-rpath,$SANLIB"
fi
# -dynamiclib and -no_warn_duplicate_libraries are Apple's ld; GNU ld rejects both.
if [ -n "$sdk" ]; then shr="-dynamiclib $san -Wl,-no_warn_duplicate_libraries"; else shr="-shared $san"; fi
sed -i -e "s|^export GCCOPTS=.*|export GCCOPTS= -Wno-pointer-sign -Wno-implicit-function-declaration -fno-builtin -g -O1 -fno-omit-frame-pointer $san -fPIC -I\$(ROOTDIR)/lib/skin_parser|" \
    -e "s|^export LDOPTS=.*|export LDOPTS=-lpthread -lm -ldl $san -L$work/stub -lassertshim|" \
    -e 's|^export GLOBAL_LDOPTS=.*|export GLOBAL_LDOPTS=|' \
    -e "s|^export SHARED_LDFLAGS=.*|export SHARED_LDFLAGS=$shr|" "$B/Makefile"
# the SID codec (gcc's nested functions) does not build with clang: not needed here
# hibyr1.h defines HAVE_SLOPPY_UI, so the DSP proc database names CONVOLVER, but
# the file defining that entry (apps/sloppy/sloppy_ir_dsp.c) is not among warble's
# objects. Build it with the same flags make used for its own sources and hand it
# to warble.make, which links $(WARBLE_EXTRA_OBJ) when set.
# Derive the compile flags from what make prints for one of its own sources. The
# first `make -n` in a fresh tree prints only directory creation, so ask for the
# object explicitly.
mkdir -p "$B/lib/rbcodec/dsp"
hdr=$(cd "$B" && make -n "$B/lib/rbcodec/dsp/dsp_core.o" 2>/dev/null | grep -m1 " -c .*dsp_core.c")
if [ -z "$hdr" ]; then
    echo "warning: no compile line for dsp_core.o; the sloppy IR DSP objects are skipped"
fi
if [ -n "$hdr" ]; then
    mkdir -p "$B/lib/rbcodec/dsp"
    flags=$(printf '%s' "${hdr%% -c *}" | sed 's/`[^`]*`//g')
    # sloppy_ir_dsp.c calls into sloppy_ir.c and logs through sl_log(), which is
    # defined in the app's main file. Neither is part of this test: compile the
    # IR implementation and give sl_log a silent stub.
    cat > "$B/sl_log_stub.c" <<'EOS'
#include <stdarg.h>
#include <stdio.h>
void sl_log(const char *fmt, ...)
{
    va_list ap; (void)fmt; va_start(ap, fmt); va_end(ap);
}
/* the IR code asks the network layer for the card root; no networking here */
const char *sl_net_card_root(void) { return "/"; }
EOS
    $flags -c "$repo/apps/sloppy/sloppy_ir_dsp.c" -o "$B/sloppy_ir_dsp.o"
    $flags -c "$repo/apps/sloppy/sloppy_ir.c" -o "$B/sloppy_ir.o"
    $flags -c "$repo/apps/sloppy/sloppy_conv.c" -o "$B/sloppy_conv.o"
    $flags -c "$B/sl_log_stub.c" -o "$B/sl_log_stub.o"
    extra="$B/sloppy_ir_dsp.o $B/sloppy_ir.o $B/sloppy_conv.o $B/sl_log_stub.o"
fi
(cd "$B" && make -j8 WARBLE_EXTRA_OBJ="$extra" "$B/warble.hibyr1" >make.log 2>&1) || true
[ -x "$B/warble.hibyr1" ] || { echo "FAIL: warble did not build (see make.log)"; cp "$B/make.log" /tmp/sloppy-decode-make.log; exit 1; }
cat > "$work/mut.c" <<'EOF'
/* mut <file> <seed> <out>: one damaged copy, the same for the same seed */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
static unsigned rs;
static unsigned rnd(void) { rs = rs * 1103515245u + 12345u; return rs >> 8; }
int main(int argc, char **argv)
{
    static const uint32_t words[] = { 0xffffffffu, 0x7fffffffu, 0x80000000u, 0, 0xfffffff0u, 0x10000 };
    static const unsigned char bytes[] = { 0, 0xff, 0x7f, 0x80, 0xfe, 1 };
    FILE *f = argc == 4 ? fopen(argv[1], "rb") : NULL;
    if (!f) return 2;
    fseek(f, 0, SEEK_END); size_t len = (size_t)ftell(f); fseek(f, 0, SEEK_SET);
    unsigned char *m = malloc(len + 4);
    if (!len || fread(m, 1, len, f) != len) return 2;
    fclose(f);
    rs = (unsigned)atoi(argv[2]);
    for (int j = 0, k = 1 + rnd() % 8; j < k; j++) {
        size_t at = rnd() % len;
        if (rnd() % 2) at = rnd() % (len < 4096 ? len : 4096);   /* half in the headers */
        uint32_t v;
        switch (rnd() % 6) {
        case 0: m[at] ^= 1u << (rnd() % 8); break;
        case 1: m[at] = bytes[rnd() % 6]; break;
        case 2: v = words[rnd() % 6]; if (at + 4 <= len) memcpy(m + at, &v, 4); break;
        case 3: v = __builtin_bswap32(words[rnd() % 6]); if (at + 4 <= len) memcpy(m + at, &v, 4); break;
        case 4: if (rnd() % 3 == 0) len = at + 1; else m[at] ^= 0x80; break;
        default: m[at] = (unsigned char)rnd(); break;
        }
    }
    f = fopen(argv[3], "wb"); fwrite(m, 1, len, f); fclose(f);
    return 0;
}
EOF
"$CC_ABS" -O1 -w -o "$work/mut" "$work/mut.c"

export ASAN_OPTIONS=detect_leaks=0:allocator_may_return_null=1 UBSAN_OPTIONS=print_stacktrace=1
# play one file, from its start and then from its middle (a byte offset, as
# Your taste starts its clips); prints why it failed, if it did. A division
# by zero is a crash on the R1 (MIPS traps it): UBSan's report of one counts.
play1() {
    local rc=0
    timeout -s KILL 10 "$B/warble.hibyr1" -c "wait=13230000:halt=1$2" "$1" /dev/null >/dev/null 2>"$work/err" || rc=$?
    if [ $rc -eq 137 ]; then echo "hang$3"
    elif grep -q "ERROR: AddressSanitizer\|ROCKBOX ASSERT\|runtime error: division by zero" "$work/err"; then
        echo "$(grep -m1 -E "ERROR: AddressSanitizer|ROCKBOX ASSERT|runtime error: division by zero" "$work/err")$3"
        grep -m3 -E "^ +#[0-9]+ " "$work/err"
    elif [ $rc -ge 128 ]; then echo "signal $((rc - 128))$3"
    fi
}
play() {
    local why size
    why=$(play1 "$1" "" "")
    [ -n "$why" ] && { echo "$why"; return; }
    size=$(wc -c < "$1" | tr -d ' ')
    play1 "$1" ":offset=$((size / 2))" " (from byte $((size / 2)))"
}
status=0
# Gapless: a tone of an odd number of frames, encoded the way a Mac or
# iTunes does (AAC with its priming and padding noted) and as FLAC, comes
# out of the decoder the same length to the frame: the encoder's silence is
# trimmed, nothing of the song is. (MP3: no encoder here to make one.)
python3 -I - "$work/tone.wav" <<'PY'
import math, struct, sys, wave
n = 88237                                   # 2 s and 37 frames at 44.1 kHz
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(44100)
w.writeframes(b''.join(struct.pack('<hh', int(9000 * math.sin(i * 0.0627)), int(9000 * math.sin(i * 0.0313))) for i in range(n)))
w.close()
PY
frames() { python3 -I -c 'import sys,wave; print(wave.open(sys.argv[1]).getnframes())' "$1"; }
want=$(frames "$work/tone.wav")
for kind in "m4af aac m4a" "flac flac flac"; do
    read -r ff df ext <<< "$kind"
    if ! afconvert -f "$ff" -d "$df" "$work/tone.wav" "$work/tone.$ext" >/dev/null 2>&1; then echo "skip gapless .$ext: afconvert can't write it"; continue; fi
    "$B/warble.hibyr1" "$work/tone.$ext" "$work/out-$ext.wav" >/dev/null 2>"$work/err" || true
    got=$(frames "$work/out-$ext.wav" 2>/dev/null || echo 0)
    if [ "$got" = "$want" ]; then echo "ok  gapless .$ext: $got frames in, $got out"
    else echo "FAIL gapless .$ext: $want frames in, $got out ($(grep -m1 Trim "$work/err" || echo no trim))"; status=1; fi
done
for f in "$test_dir"/decode/*; do
    why=$(play "$f")
    if [ -n "$why" ]; then echo "FAIL decode/$(basename "$f"): $why"; status=1; fi
done
[ $status = 0 ] && echo "ok  decode/: $(ls "$test_dir/decode" | wc -l | tr -d ' ') files that once crashed or hung"
for s in "$@"; do
    b=$(basename "$s"); bad=0
    for i in $(seq 1 "$n"); do
        m="$work/runs/$i.${b##*.}"
        "$work/mut" "$s" "$i" "$m"
        why=$(play "$m")
        if [ -n "$why" ]; then
            cp "$m" "/tmp/sloppy-decode-$b-$i.${b##*.}"
            echo "FAIL $b, damaged copy $i (kept in /tmp/sloppy-decode-$b-$i.${b##*.}): $why"; bad=1; status=1
        fi
        rm -f "$m"
    done
    [ $bad = 0 ] && echo "ok  $b: $n damaged copies played"
done
exit $status
