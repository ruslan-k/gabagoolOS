#!/bin/bash
# The launcher's argument parsing and session lock, through the real code.
set -eu
cd "$(dirname "$0")/../../.."
src=utils/m6-hosted/m6_gaba_launch.c
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# main() becomes launcher_main() so the test can call it without the process
# ending at the first _exit.
sed 's/^int main(int argc,char \*\*argv) {/int launcher_main(int argc,char **argv) {/' \
    "$src" > "$tmp/launch.inc"
grep -q "launcher_main" "$tmp/launch.inc" || { echo "FAIL: main not renamed"; exit 1; }

gcc -std=gnu99 -g -Wall -Wno-unused-function -I"$tmp" \
    -o "$tmp/t" utils/m6-hosted/tests/launcher_args_test.c -x c "$tmp/launch.inc" 2>&1 | head -8
[ -x "$tmp/t" ] || { echo "FAIL: did not build"; exit 1; }
mkdir -p "$tmp/base"
M6_SESSION_BASE="$tmp/base" "$tmp/t" "$tmp/base" || exit 1

# The session lock, driven through the real lock_take(): one owner, refused
# while that owner is alive, reclaimed when it is gone or from another boot.
gcc -std=gnu99 -g -Wall -Wno-unused-function -o "$tmp/lchk" "$src" 2>&1 | head -8
[ -x "$tmp/lchk" ] || { echo "FAIL: launcher did not build"; exit 1; }
"$tmp/lchk" --lock-check="$tmp/lock" || exit 1
# --sha says what is really on the disk; compare it against sha256sum, and
# refuse a file that is not there.
[ "$("$tmp/lchk" --sha="$src")" = "$(sha256sum "$src")" ] || { echo "FAIL --sha disagrees with sha256sum"; exit 1; }
"$tmp/lchk" --sha="$tmp/nothing" >/dev/null 2>&1 && { echo "FAIL --sha passed a missing file"; exit 1; }
echo "sha check ok"
"$tmp/lchk" --verdict-check="$tmp/verdict" || exit 1
# Descriptors a caller left open must not cross into the exec, and the two
# backlight descriptors must.  Proved with a real exec of a shell.
"$tmp/lchk" --fd-check="$tmp/fd" || exit 1

echo "ok"
