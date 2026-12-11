#!/bin/bash
# The watchdog lock: one copy, and a dead holder does not wedge it.
#
# The device ran 437 copies of this loop, each polling netstat over every
# process, which is O(N^2) and took the M6 to load 278.  The lock is the fix.
# A lock that wedges when its holder is killed would leave adbd unguarded, so
# both directions are tested against the real file: a live holder is refused, a
# dead one is taken over.
set -u
cd "$(dirname "$0")/.."
src=utils/m6-hosted/adb_watchdog.sh
[ -f "$src" ] || { echo "FAIL: $src missing, nothing tested"; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
chk() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got '$2' want '$3'"; fail=1; fi }

# Present the real script with a tmp base and a loop body that just marks that
# it was reached - everything above the loop, including the lock, is untouched.
sed 's#^while true; do$#touch "$BASE/ran2"; exit 0#' "$src" > "$tmp/wd.sh"
export ADB_WATCHDOG_BASE="$tmp"
LOCK="$tmp/adb_watchdog.lock"

# 1. With a live holder, a second copy must exit 0 and do no work.  Run a real
#    holder in the background: the lock must survive a copy that does not own it.
sed 's#^while true; do$#sleep 8; exit 0#' "$src" > "$tmp/holder.sh"
touch "$tmp/ran"
ADB_WATCHDOG_BASE="$tmp" bash "$tmp/holder.sh" &
holder=$!
sleep 1
chk "holder took the lock" "$(test -d "$LOCK" && echo y || echo n)" "y"
chk "lock names the holder" "$(cat "$LOCK/pid" 2>/dev/null)" "$holder"

bash "$tmp/wd.sh"; chk "second copy exits 0" "$?" "0"
chk "second copy did not run the loop" "$(test -f "$tmp/ran2" && echo y || echo n)" "n"
chk "holder's lock untouched" "$(cat "$LOCK/pid" 2>/dev/null)" "$holder"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rm -rf "$LOCK"

# 2. Stale lock, holder gone: taken over, not wedged.
mkdir -p "$LOCK"; echo 999999 > "$LOCK/pid"
rm -f "$tmp/ran2"
bash "$tmp/wd.sh" 2>/dev/null; chk "stale lock taken over" "$?" "0"
chk "took-over copy ran the loop" "$(test -f "$tmp/ran2" && echo y || echo n)" "y"

# 4. The holder must be read from the lock file, never from a cmdline scan:
#    a scan sees every copy including itself, which is the bug being fixed.
grep -q 'LOCK/pid' "$src" \
    && chk "holder read from the lock file" "y" "y" \
    || chk "holder read from the lock file" "n" "y"

[ "$fail" = 0 ] && echo "all ok" || echo "FAILURES"
exit "$fail"
