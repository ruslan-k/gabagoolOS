#!/system/bin/sh
# Keep adbd reachable on TCP 5555.  Installed at /data/local/tmp/adb_watchdog.sh
# and started by adb_watchdog.service.sh, which owns the single-respawn policy.
#
# Why this file refuses to run when another copy is alive: the loop below polls
# with `netstat -ltn` every 20 s.  netstat walks /proc/net/* for every process
# on the device, so N watchdogs cost O(N^2) work and N of them is not a linear
# slowdown.  When this file leaked into 437 copies the M6 sat at load 278 with
# /proc/stat reporting no idle time at all, and no test could be measured.
# The check has to happen before anything expensive, and it has to count
# cmdlines: Android's `ps` truncates NAME to /system/bin/sh, so grepping ps for
# this name finds nothing no matter how many copies run.
# Base directory is overridable so the lock can be exercised on a host, where
# /data does not exist.  On the device it is always /data/local/tmp.
BASE=${ADB_WATCHDOG_BASE:-/data/local/tmp}
LOG=$BASE/adb_watchdog.log
LOCK=$BASE/adb_watchdog.lock

mkdir -p "$BASE"

# Second instance exits rather than duplicating the loop.
if [ -d "$LOCK" ]; then
    holder=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -n "$holder" ] && [ -d "/proc/$holder" ] && [ "$holder" != "$$" ]; then
        exit 0
    fi
    rm -rf "$LOCK"
fi
if ! mkdir "$LOCK" 2>/dev/null; then
    exit 0
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT INT TERM

[ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 200000 ] && mv -f "$LOG" "$LOG.1"
echo "$(date '+%m-%d %H:%M:%S') watchdog started (pid $$)" >> "$LOG"

while true; do
    if ! getprop init.svc.adbd | grep -q running; then
        echo "$(date '+%m-%d %H:%M:%S') adbd down -> start" >> "$LOG"
        start adbd
        sleep 5
    fi
    if ! netstat -ltn 2>/dev/null | grep -q ':5555 '; then
        echo "$(date '+%m-%d %H:%M:%S') 5555 not listening -> setprop + restart adbd" >> "$LOG"
        setprop service.adb.tcp.port 5555
        stop adbd; start adbd
        sleep 5
        netstat -ltn 2>/dev/null | grep -q ':5555 ' \
            && echo "$(date '+%m-%d %H:%M:%S') 5555 back up" >> "$LOG"
    fi
    sleep 20
done
