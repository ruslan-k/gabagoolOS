#!/bin/sh
# Does the keep-alive guard see an already-running watchdog?
#
# The bug was a pattern that matched the guard's own command line, so the guard
# believed no watchdog was running and started one every minute.  This reproduces
# both lines with the same `ps | grep -c` shape the guard uses, against fake
# process tables, and requires the right answer from each.
#
#   run-adb-watchdog-guard-test.sh
set -u

guard=utils/m6-hosted/adb_watchdog.service.sh

# The guard's own pattern, taken from the script so the test cannot drift.
pattern=$(sed -n 's/.*grep -c "\(.*\)".*/\1/p' "$guard")
[ -n "$pattern" ] || { echo "FAIL: no pattern found in $guard"; exit 1; }

# Three process tables: nothing running, one watchdog, and the guard's own line
# on its own (which must NOT count as a watchdog).
none='PID   PPID  NAME
1     0     /init
397   1     /system/bin/sh'
one="$none
483   1     /system/bin/sh /data/local/tmp/adb_watchdog.sh"
guard_only="$none
599   1     /system/bin/sh /data/adb/service.d/adb_watchdog.sh"

count() {
    printf '%s\n' "$1" | grep -c "$pattern"
}

fail=0
check() {
    got=$(count "$2")
    if [ "$got" -ne "$3" ]; then
        echo "FAIL: $1: expected $3, got $got (pattern $pattern)"
        fail=1
    else
        echo "ok: $1 -> $got"
    fi
}

check "no watchdog"         "$none"       0
check "one watchdog"        "$one"        1
check "guard's own line"    "$guard_only" 0

# The old pattern is what made the guard spawn forever: it matches its own line.
old='[a]db_watchdog.sh'
if printf '%s\n' "$guard_only" | grep -q "$old"; then
    echo "ok: the old pattern matched the guard itself, as reported"
else
    echo "FAIL: the old pattern no longer reproduces the bug; re-check the finding"
    fail=1
fi

exit $fail
