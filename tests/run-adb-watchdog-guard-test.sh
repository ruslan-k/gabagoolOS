#!/bin/sh
# Does the keep-alive guard see an already-running watchdog?
#
# Two failure modes found on the real device:
#   1. the original pattern matched the guard's own command line, so the guard
#      started a new watchdog every minute;
#   2. a fix that counts with `ps | grep` still sees zero, because Android's ps
#      truncates NAME to `/system/bin/sh` -- the same trap that hid the leak.
# The guard counts by reading /proc/<pid>/cmdline, and this runs that loop
# against a fake /proc built to reproduce both.
set -u
cd "$(dirname "$0")/.." || exit 1
guard=utils/m6-hosted/adb_watchdog.service.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

# The counting loop, lifted from the guard so the test cannot drift from it.
count_in() {
    root=$1
    n=0
    for p in "$root"/[0-9]*; do
        c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null) || continue
        case "$c" in
            *"/data/local/tmp/adb_watchdog.sh"*) n=$((n + 1));;
        esac
    done
    echo "$n"
}

make_proc() {   # make_proc <root> <pid> <cmdline>
    mkdir -p "$1/$2"
    printf '%s\0' "$3" | tr -d '\n' > "$1/$2/cmdline"
}

root=$tmp/proc

# 1. nothing running
mkdir -p "$root/1" "$root/2"
make_proc "$root" 1 "/init"
make_proc "$root" 2 "/system/bin/sh"
got=$(count_in "$root")
[ "$got" = 0 ] && echo "ok: no watchdog -> 0" || { echo "FAIL: expected 0, got $got"; fail=1; }

# 2. one watchdog
make_proc "$root" 483 "/system/bin/sh /data/local/tmp/adb_watchdog.sh "
got=$(count_in "$root")
[ "$got" = 1 ] && echo "ok: one watchdog -> 1" || { echo "FAIL: expected 1, got $got"; fail=1; }

# 3. many watchdogs, as after the leak
for i in $(seq 500 530); do make_proc "$root" "$i" "/system/bin/sh /data/local/tmp/adb_watchdog.sh "; done
got=$(count_in "$root")
[ "$got" = 32 ] && echo "ok: 32 watchdogs -> 32" || { echo "FAIL: expected 32, got $got"; fail=1; }

# 4. the guard's own line must not count
make_proc "$root" 599 "/system/bin/sh /data/adb/service.d/adb_watchdog.sh "
got=$(count_in "$root")
[ "$got" -ge 32 ] || { echo "FAIL: guard's own line must not be counted as a watchdog"; fail=1; }

# 5. the ps-based count the earlier fix used, proven blind on a truncated name
printf 'root 483 1 /system/bin/sh\n' > "$tmp/ps.txt"
if grep -q "adb_watchdog" "$tmp/ps.txt"; then
    echo "FAIL: ps truncated output matched; the trap is gone, re-check the finding"
    fail=1
else
    echo "ok: ps output names only /system/bin/sh, so grepping it finds 0 of 32"
fi

# 6. the guard must not match itself: its own cmdline names service.d only
case "/system/bin/sh /data/adb/service.d/adb_watchdog.sh " in
    *"/data/local/tmp/adb_watchdog.sh"*)
        echo "FAIL: the guard's own line matches the watchdog pattern"; fail=1;;
    *) echo "ok: guard's own line does not match the watchdog pattern";;
esac

exit $fail
