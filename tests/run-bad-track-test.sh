#!/bin/bash
set -eu
cc -std=c99 -Wall -Wextra -Werror -O2 apps/sloppy/tests/bad_track_test.c -o /tmp/sloppy-bad-track-test
/tmp/sloppy-bad-track-test
echo "bad-track-test: ok"
