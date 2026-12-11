#!/bin/sh
# The art job must not cache a decode failure the next try could outlive.
set -e
cd "$(dirname "$0")"
cc=${CC:-gcc}
$cc -Wall -Wextra -std=c99 -o /tmp/art_retry_test art_retry_test.c
/tmp/art_retry_test
