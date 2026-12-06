#!/bin/sh
# The UI waits for a background cover decode only so long.
set -e
cd "$(dirname "$0")"
cc=${CC:-gcc}
$cc -Wall -Wextra -std=c99 -o /tmp/art_wait_test art_wait_test.c
/tmp/art_wait_test
