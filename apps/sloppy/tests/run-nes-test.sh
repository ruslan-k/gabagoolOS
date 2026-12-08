#!/bin/sh
# The Arcade's NES core and front end on the hand-made test cartridge
# (nes_test.c), then again under the address and undefined-behaviour
# sanitizers, then a check that the sound chip's code has no floating point
# left (the R1 has no FPU worth the name: about 50 cycles an operation).
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH= cd -- "$test_dir/../../.." && pwd)
nes="$repo/apps/sloppy/nes"
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-nes.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
core=$(find "$nes" -name '*.c' | sort)
# the core and glue count their memory through the test's t_ functions
count="-Dmalloc=t_malloc -Dcalloc=t_calloc -Drealloc=t_realloc -Dfree=t_free -Dstrdup=t_strdup"

build() {   # build <name> <flags>
    mkdir -p "$work/$1"
    for c in $core; do
        o="$work/$1/$(echo "${c#$nes/}" | tr / _).o"
        ${CC:-cc} -std=gnu99 $2 -Wall -Wno-unused-function -Wno-unused-variable -Wno-unused-but-set-variable \
            -I"$test_dir/nes_stubs" $count -c "$c" -o "$o"
    done
    ${CC:-cc} -std=gnu99 $2 -Wall -I"$test_dir/nes_stubs" -c "$test_dir/nes_test.c" -o "$work/$1/test.o"
    ${CC:-cc} $2 "$work/$1"/*.o -o "$work/$1/nes-test"
}

build plain "-O2 -g"
mkdir -p "$work/card"
"$work/plain/nes-test" "$work/card"

build san "-O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer"
mkdir -p "$work/card-san"
ASAN_OPTIONS=detect_leaks=0 "$work/san/nes-test" "$work/card-san" >/dev/null
echo "PASS: the same under the address and undefined-behaviour sanitizers"

# no float or double left in the sound chip or the frame loop, in the
# source or in what the compiler made of it
if grep -nwE 'float|double' "$nes/nes/apu.c" "$nes/nes/apu.h" "$nes/nes/nes.c"; then
    echo "FAIL: floating point in the NES sound or frame code"; exit 1
fi
apu="$work/plain/nes_apu.c.o"
if nm "$apu" 2>/dev/null | grep -E ' U .*(float|fix|__(add|sub|mul|div)[sd]f3|__aeabi_[fd])'; then
    echo "FAIL: soft-float calls in apu.o"; exit 1
fi
if objdump -d "$apu" 2>/dev/null | grep -qE '\b(scvtf|ucvtf|fcvtz[su]|fmul|fdiv|fadd|fsub|cvtsi2s[sd]|mulss|mulsd|divss|divsd|addss|addsd)\b'; then
    echo "FAIL: floating-point instructions in apu.o"; exit 1
fi
echo "PASS: no floating point in the NES sound chip (source, symbols, instructions)"
