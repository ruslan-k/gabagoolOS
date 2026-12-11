#!/bin/bash
# Run every art/Ogg/FLAC test and tell the three outcomes apart.
#
# Three of these skip when ffmpeg or the sanitizer runtime is missing. Before
# this runner they exited 0 on skip, so a host without ffmpeg reported a clean
# pass for tests that had not run. Exit 77 is the convention for "skipped", and
# it is counted separately here.
set -u
cd "$(dirname "$0")/.."

tests="
apps/sloppy/tests/run-base64-test.sh
apps/sloppy/tests/run-flac-meta-test.sh
apps/sloppy/tests/run-flac-picture-test.sh
apps/sloppy/tests/run-flac-picture-real-test.sh
apps/sloppy/tests/run-ogg-picture-consumer-test.sh
apps/sloppy/tests/run-ogg-version-test.sh
apps/sloppy/tests/run-art-alloc-test.sh
apps/sloppy/tests/run-art-scaled-test.sh
apps/sloppy/tests/run-art-wall-test.sh
apps/sloppy/tests/run-art-asan-test.sh
apps/sloppy/tests/run-pic-reuse-test.sh
apps/sloppy/tests/run-stb-corrupt-test.sh
apps/sloppy/tests/run-vorbis-cross-page-test.sh
utils/m6-hosted/tests/run-launcher-args-test.sh
tests/run-m6-gate-test.sh
tests/run-adb-watchdog-guard-test.sh
"

pass=0; fail=0; skip=0; failed=""; skipped=""
for t in $tests; do
    [ -f "$t" ] || { printf '%-44s MISSING\n' "$(basename "$t")"; fail=$((fail+1)); continue; }
    out=$(bash "$t" 2>&1); rc=$?
    case $rc in
        0)  printf '%-44s ok\n' "$(basename "$t")"; pass=$((pass+1)) ;;
        77) printf '%-44s SKIP\n' "$(basename "$t")"; skip=$((skip+1)); skipped="$skipped $t" ;;
        *)  printf '%-44s FAIL (rc=%d)\n' "$(basename "$t")" "$rc"; fail=$((fail+1))
            failed="$failed $t"; printf '%s\n' "$out" | tail -4 | sed 's/^/      /' ;;
    esac
done

echo
echo "passed=$pass failed=$fail skipped=$skip"
[ -n "$skipped" ] && echo "skipped:$skipped"
[ -n "$failed" ] && echo "failed:$failed"
[ "$fail" = 0 ] || exit 1
# 77 too, so a caller piping this into a pass/fail decision sees "not all ran".
[ "$skip" = 0 ] || exit 77
exit 0
