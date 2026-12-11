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
    # Count by cmdline, not by `ps` output: Android's ps truncates NAME to
    # /system/bin/sh, so grepping it finds zero watchers however many run.
    n=0
    for p in /proc/[0-9]*; do
      [ "$p" = "/proc/$$" ] && continue
      c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null) || continue
      case "$c" in
        *"/data/local/tmp/adb_watchdog.sh"*) n=$((n + 1));;
      esac
    done
    if [ "$n" -eq 0 ] && [ -x /data/local/tmp/adb_watchdog.sh ]; then
      /system/bin/setsid /system/bin/sh /data/local/tmp/adb_watchdog.sh >/dev/null 2>&1 &
    fi
    sleep 60
  done
) &
