#!/bin/bash
# Reusing the picture slot must not leak the worker thread.
#
# The real sl_pic_start()/sl_pic_poll() are compiled out of sloppy_art.c, with
# only the pieces they need (the state, the worker, stb_fit565).  The test drives
# the "finished but never polled" path, which used to free the pixels and reset
# the state without joining the thread.
set -u
cd "$(dirname "$0")/../../.."
test_dir=apps/sloppy/tests
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Throw the parts of sloppy_art.c this test needs into one include, by line
# range: the pieces are separated by other jobs and name-grabbing overlaps them.
python3 - apps/sloppy/sloppy_art.c "$tmp/pic_unit.inc" <<'EXTRACT'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()

def between(a, b):              # from the line starting with a, up to the one starting with b
    i = src.index("\n" + a)
    j = src.index("\n" + b, i)
    return src[i+1:j] + "\n"

parts = ['#define STB_IMAGE_IMPLEMENTATION\n#include "stb_image.h"\n']
parts.append(between("static long art_mem_available_kb(void)", "/* One job at a time."))
parts.append(between("static uint16_t *stb_fit565(", "static void *stb_worker("))
parts.append(between("static struct pic_job {", "static void *pic_worker("))
parts.append(between("static void *pic_worker(", "int sl_pic_start("))
parts.append(between("int sl_pic_start(", "int sl_pic_poll("))
parts.append(between("int sl_pic_poll(", "static struct wall_job {"))
pathlib.Path(sys.argv[2]).write_text("".join(parts))
EXTRACT

# Whatever sloppy_art.c expects from the rest of the app.
cat > "$tmp/stubs.h" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <pthread.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <sys/resource.h>
#define SL_ART_GRID 240
#define STB_HEADROOM_KB 2048
#define SL_PIC_STARTED 1
#define SL_PIC_BUSY 2
#define SL_PIC_UNREADABLE 3
#define SL_PIC_TOO_BIG 4
#define yield() sched_yield()
#include <sched.h>
static inline void sl_log(const char *f, ...) { (void)f; }
static int art_mem_test_kb;
static inline void big_wait(int x) { (void)x; }
#define BIG_PICTURE 1
static int art_big;
#define BIG_FREE 0
static inline void big_free(void) { __atomic_store_n(&art_big, BIG_FREE, __ATOMIC_RELEASE); }
EOF

gcc -O1 -std=gnu99 -Wall -Wno-unused-function -Wno-sign-compare \
    -I "$tmp" -I "$test_dir" -I lib/stb -I apps/sloppy \
    -include "$tmp/stubs.h" \
    -o "$tmp/t" -x c "$test_dir/pic_reuse_test.c" -x c "$tmp/pic_unit.inc" \
    -lpthread -lm 2>&1 | grep -v "^$" | head -20

[ -x "$tmp/t" ] || { echo "FAIL: the test did not build"; exit 1; }
"$tmp/t"
