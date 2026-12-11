#!/bin/sh
# The 101-position slider mapping is pure; test it without a player.
set -e
cd "$(dirname "$0")/.."
bin=$(mktemp "${TMPDIR:-/tmp}/volume-mapping.XXXXXX")
trap 'rm -f "$bin"' EXIT
${CC:-cc} -std=c99 -Wall -Wextra -Iapps/sloppy tests/volume_mapping_test.c -o "$bin"
"$bin"
