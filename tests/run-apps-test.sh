#!/bin/bash
# Host test for the apps.txt file format used by Arrange apps and games.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
cc=${CC:-cc}
tmp=${TMPDIR:-/tmp}/m6-apps-test.$$
trap 'rm -f "$tmp"' EXIT
"$cc" -std=c99 -Wall -Wextra -Werror -I"$repo/apps/sloppy" \
    "$repo/apps/sloppy/tests/apps_test.c" -o "$tmp"
"$tmp"
