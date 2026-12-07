#!/system/bin/sh
# Magisk late_start service: keep the adb watchdog running.
#
# The guard used to be
#     ! /system/bin/ps | /system/bin/grep -q "[a]db_watchdog.sh"
# inside this file, whose own process is
#     /system/bin/sh /data/adb/service.d/adb_watchdog.sh
# so the pattern matched the guard itself, the test was always true, and a new
# watchdog was started every 60 s.  On the M6 that reached 400+ orphaned
# /system/bin/sh processes and a load average above 200, which makes the whole
# device unusable for measurement.
#
# Match the watchdog's own path, not a substring that this file also contains,
# and count so a stray extra instance is visible.
(
  while true; do
    n=$(/system/bin/ps | /system/bin/grep -c "[/]data/local/tmp/adb_watchdog[.]sh")
    # grep -c reports 0 when nothing matches; this guard's cmdline names
    # service.d, not the tmp path, so it is not counted.
    if [ "$n" -eq 0 ] && [ -x /data/local/tmp/adb_watchdog.sh ]; then
      /system/bin/setsid /system/bin/sh /data/local/tmp/adb_watchdog.sh >/dev/null 2>&1 &
    fi
    sleep 60
  done
) &
