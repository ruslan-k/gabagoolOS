#!/bin/sh
# The original release year (upstream 1.5) is parsed by parse_tag and stored in
# the tag database as its own numeric tag.  This checks the parser; the schema
# side is covered by the magic bump and the field being written in tagcache.c.
set -e
cd "$(dirname "$0")/../../.."
cc=${CC:-$(command -v cc || command -v gcc)}
sim=${SIMBUILD:-$PWD/../sim-build}
work=$(mktemp -d "${TMPDIR:-/tmp}/meta-origyear.XXXXXX")
trap 'rm -rf "$work"' EXIT

inc="-I$sim -I$PWD/firmware/include -I$PWD/firmware/export -I$PWD/firmware \
-I$PWD/firmware/kernel/include -I$PWD/firmware/target/hosted -I$PWD/firmware/target/hosted/sdl \
-I$PWD/apps -I$PWD/lib/rbcodec -I$PWD/lib/rbcodec/metadata -I$PWD/uisimulator/common \
-I$PWD/uisimulator/sdl -I$PWD/lib/lvgl"
defs="-D_GNU_SOURCE -DSIMULATOR -DFIIO_M6_LINUX -DDEBUG -std=gnu99 -O1 -w"

# parse_replaygain lives in replaygain.c, which drags in more of Rockbox than
# this test needs; a stub keeps the link honest.
cat > "$work/stub.c" <<'EOF'
#include <sys/types.h>
#include "metadata.h"
void parse_replaygain(const char *key, const char *value, struct mp3entry *id3)
{
    (void)key; (void)value; (void)id3;
}
/* file-level helpers of the real parser; parse_tag never reaches them */
ssize_t sim_read(int fd, void *buf, size_t n) { (void)fd; (void)buf; (void)n; return -1; }
off_t sim_lseek(int fd, off_t off, int whence) { (void)fd; (void)off; (void)whence; return -1; }
int getid3v2len(int fd) { (void)fd; return 0; }
EOF

eval "$cc $defs $inc \"$work/stub.c\" lib/rbcodec/metadata/metadata_common.c \
    apps/sloppy/tests/meta_origyear_test.c -o \"$work/t\""
"$work/t"
