#!/system/bin/sh
# One sample of what a battery run needs. Cheap, read-only, safe to run often.
c=/sys/class/power_supply/battery
echo "ts=$(date +%s)"
echo "cap=$(cat $c/capacity 2>/dev/null)"
echo "status=$(cat $c/status 2>/dev/null)"
echo "volt=$(cat $c/voltage_now 2>/dev/null)"
echo "cur=$(cat $c/current_now 2>/dev/null)"
echo "temp=$(cat $c/temp 2>/dev/null)"
echo "cpu0=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null)"
play=$(pidof libc.so 2>/dev/null)
echo "player=${play:-none}"
if [ -n "$play" ]; then
    # toybox has no awk; sed gets the VmRSS value.
    echo "rss=$(sed -n 's/^VmRSS:[[:space:]]*\([0-9]*\).*/\1/p' /proc/$play/status 2>/dev/null)k"
    st=$(cat /proc/asound/card0/pcm0p/sub0/status 2>/dev/null | head -1)
    echo "pcm=$st"
fi
br=$(cat /sys/class/backlight/*/brightness 2>/dev/null | head -1)
echo "bl=$br"
