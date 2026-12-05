#!/bin/sh
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
work=$(mktemp -d "${TMPDIR:?}/m6-bt-reader.XXXXXX")
trap 'rm -f "$work/test"; rmdir "$work"' EXIT HUP INT TERM
"${CC:-gcc}" -std=c11 -O2 -Wall -Wextra -Werror -fanalyzer \
    -D_FORTIFY_SOURCE=2 -fstack-protector-strong \
    "$repo/apps/sloppy/tests/m6_bt_snapshot_test.c" -o "$work/test"
"$work/test"
