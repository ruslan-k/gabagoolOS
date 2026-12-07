#!/bin/sh
# power-profile.sh must produce a stable CSV from sysfs alone, and must leave
# a field empty (not zero) when its node is missing.  Runs against a fake tree.
set -e
cd "$(dirname "$0")/.."
script=utils/m6-hosted/power-profile.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/power-prof.XXXXXX")
trap 'rm -rf "$work"' EXIT

R=$work/root
mkdir -p "$R/sys/class/power_supply/battery" "$R/sys/class/power_supply/sec-fuelgauge" \
         "$R/sys/devices/system/cpu/cpu0/cpufreq" "$R/sys/devices/system/cpu/cpu4/cpufreq" \
         "$R/sys/class/thermal/thermal_zone1" "$R/sys/class/graphics/fb0" "$R/proc"
echo 4196000 > "$R/sys/class/power_supply/battery/voltage_now"
echo "-123000" > "$R/sys/class/power_supply/battery/current_avg"
echo 78        > "$R/sys/class/power_supply/battery/capacity"
echo 252       > "$R/sys/class/power_supply/battery/temp"
echo 4196      > "$R/sys/class/power_supply/sec-fuelgauge/voltage_avg"
echo 34000     > "$R/sys/class/thermal/thermal_zone1/temp"
echo 1008000   > "$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq"
echo 1800000   > "$R/sys/devices/system/cpu/cpu4/cpufreq/scaling_cur_freq"
echo 0         > "$R/sys/class/graphics/fb0/blank"
echo "0.42 0.30 0.25 1/120 12345" > "$R/proc/loadavg"

POWER_ROOT=$R POWER_OUT=$work/p.csv POWER_DUR=3 POWER_IV=1 POWER_RUN=t1 \
    sh "$script" idle 3 1 > "$work/log" 2>&1

[ "$(head -1 "$work/p.csv" | cut -d, -f1)" = ts ] || { echo "power-profile-test: FAIL header" >&2; exit 1; }
rows=$(($(wc -l < "$work/p.csv") - 1))
[ "$rows" -ge 2 ] || { echo "power-profile-test: FAIL rows=$rows" >&2; exit 1; }

# Row fields: 1 ts, 2 run, 3 label, 4 tag, 5 artifact, 6 volt, 7 curr, 8 pwr
row=$(sed -n 2p "$work/p.csv")
[ "$(echo "$row" | cut -d, -f6)" = 4196 ] || { echo "power-profile-test: FAIL volt: $row" >&2; exit 1; }
[ "$(echo "$row" | cut -d, -f7)" = -123 ] || { echo "power-profile-test: FAIL current (uA to mA): $row" >&2; exit 1; }
[ "$(echo "$row" | cut -d, -f8)" = -516 ] || { echo "power-profile-test: FAIL power mW: $row" >&2; exit 1; }
[ "$(echo "$row" | cut -d, -f9)" = 78 ]  || { echo "power-profile-test: FAIL capacity: $row" >&2; exit 1; }

# Absent nodes (no rss, no pcm, no wifi/bt) must be empty, not 0.
f19=$(echo "$row" | cut -d, -f19)
f23=$(echo "$row" | cut -d, -f23)
[ -z "$f19" ] || { echo "power-profile-test: FAIL player pid should be empty: $row" >&2; exit 1; }
[ -z "$f23" ] || { echo "power-profile-test: FAIL pcm state should be empty: $row" >&2; exit 1; }

grep -q "power-profile: self" "$work/log" || { echo "power-profile-test: FAIL no self-overhead line" >&2; exit 1; }
echo "power-profile-test: ok ($rows rows, units and empty fields)"
