#!/bin/sh
# power-profile.sh LABEL [SECONDS] [INTERVAL]   — run on the M6, not on the host.
#
# Appends one CSV row per interval.  Missing telemetry stays empty: a zero in
# this file means a measured zero, not "the node was not there".  Integer
# sleeps only (busybox sleep rejects fractions), and the loop never blocks on
# anything but sleep, so the profiler's own cost is a few reads per interval.
#
# Environment: POWER_OUT (csv path), POWER_ROOT (prefix for tests),
# POWER_RUN (run id), POWER_ARTIFACT (sha256 of the player), POWER_TAG (what
# is running: idle, playback, ...).
set -u
LABEL=${1:-idle}
DUR=${2:-300}
IV=${3:-5}
[ "$IV" -ge 1 ] 2>/dev/null || IV=5
R=${POWER_ROOT:-}
OUT=${POWER_OUT:-/data/local/tmp/power-$LABEL.csv}
RUN=${POWER_RUN:-$(date +%Y%m%dT%H%M%S 2>/dev/null || echo run)}
ART=${POWER_ARTIFACT:-}
TAG=${POWER_TAG:-$LABEL}
B=$R/sys/class/power_supply/battery
F=$R/sys/class/power_supply/sec-fuelgauge
PCM=$R/proc/asound/card0/pcm0p/sub0/status

# [ -r ] answers no for sysfs here even as uid 0 (observed on the M6), so a
# missing node is detected by cat failing, not by a permission test.
v() { cat "$1" 2>/dev/null | tr -d ' \n'; }
# battery currents come in uA on this kernel, fuelgauge voltages in mV,
# battery voltages in uV; convert to mA and mV, and leave the field empty
# when the node is absent.
ma() {
    x=$(v "$1"); [ -n "$x" ] || return 0
    case $x in -*) neg=- ;; *) neg= ;; esac
    x=${x#-}; [ "$x" -gt 10000 ] 2>/dev/null && x=$((x / 1000))
    printf '%s%s' "$neg" "$x"
}
mv() {
    x=$(v "$1"); [ -n "$x" ] || return 0
    [ "$x" -gt 100000 ] 2>/dev/null && x=$((x / 1000))
    printf '%s' "$x"
}

if [ ! -s "$OUT" ]; then
    echo "ts,run,label,tag,artifact,volt_mv,curr_ma,pwr_mw,cap_pct,batt_temp_c,cpu_temp_c,cpu0_mhz,cpu4_mhz,load1,scr_state,scr_bright,wifi,bt,player_pid,player_rss_kb,player_fds,player_thr,pcm_state,hw_ptr" > "$OUT"
fi

t0=$(cut -d' ' -f1 /proc/uptime); t0=${t0%%.*}
reads_ticks() {
    st=$(cat /proc/$$/stat 2>/dev/null) || { echo 0; return; }
    set -- ${st#*) }
    echo $(($12 + $13))
}
ticks0=$(reads_ticks)
end=$((t0 + DUR))

while :; do
    now=$(cut -d' ' -f1 /proc/uptime); now=${now%%.*}
    [ "$now" -ge "$end" ] && break
    ts=$now

    volt=$(mv "$F/voltage_avg"); [ -n "$volt" ] || volt=$(mv "$B/voltage_now")
    curr=$(ma "$B/current_avg"); [ -n "$curr" ] || curr=$(ma "$B/current_now")
    pwr=
    if [ -n "$volt" ] && [ -n "$curr" ]; then
        case $curr in -*) neg=-; a=${curr#-} ;; *) neg=; a=$curr ;; esac
        pwr=$(( (volt * a) / 1000 ))
        [ -n "$neg" ] && pwr=-$pwr
    fi

    cap=$(v "$B/capacity")
    btemp=$(v "$B/temp"); [ -n "$btemp" ] && btemp=$((btemp / 10))
    ctemp=$(v "$R/sys/class/thermal/thermal_zone1/temp"); [ -n "$ctemp" ] && ctemp=$((ctemp / 1000))
    c0=$(v "$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")
    c4=$(v "$R/sys/devices/system/cpu/cpu4/cpufreq/scaling_cur_freq")
    [ -n "$c0" ] && c0=$((c0 / 1000))
    [ -n "$c4" ] && c4=$((c4 / 1000))
    load=$(cut -d' ' -f1 $R/proc/loadavg 2>/dev/null)

    scr=$(v "$R/sys/class/graphics/fb0/blank"); [ -n "$scr" ] && { [ "$scr" = 0 ] && scr=on || scr=off; }
    bright=$(v "$R/sys/class/backlight/backlight/brightness")
    [ -n "$bright" ] || bright=$(v "$R/sys/class/backlight/pwm_backlight/brightness")
    wifi=$(v "$R/sys/class/net/wlan0/operstate")
    bt=$(v "$R/sys/class/rfkill/rfkill0/state")

    pid=$(pgrep -f "[r]ockbox\.m6" 2>/dev/null | head -n 1)
    rss= fds= thr=
    if [ -n "$pid" ] && [ -r "$R/proc/$pid/status" ]; then
        rss=$(grep -m1 '^VmRSS' "$R/proc/$pid/status" 2>/dev/null | tr -s ' \t' ' ' | cut -d' ' -f2)
        thr=$(grep -m1 '^Threads' "$R/proc/$pid/status" 2>/dev/null | tr -s ' \t' ' ' | cut -d' ' -f2)
        fds=$(ls "$R/proc/$pid/fd" 2>/dev/null | wc -l)
    fi
    pstate= hwptr=
    if [ -r "$PCM" ]; then
        pstate=$(grep -m1 'state:' "$PCM" 2>/dev/null | cut -d: -f2 | tr -d ' \t')
        hwptr=$(grep -m1 'hw_ptr' "$PCM" 2>/dev/null | cut -d: -f2 | tr -d ' \t')
    fi

    echo "$ts,$RUN,$LABEL,$TAG,$ART,$volt,$curr,$pwr,$cap,$btemp,$ctemp,$c0,$c4,$load,$scr,$bright,$wifi,$bt,${pid:-},${rss:-},${fds:-},${thr:-},$pstate,$hwptr" >> "$OUT"
    sleep "$IV"
done

ticks1=$(reads_ticks)
hz=$(getconf CLK_TCK 2>/dev/null || echo 100)
pct100=$(( (ticks1 - ticks0) * 10000 / hz / (DUR > 0 ? DUR : 1) ))
echo "power-profile: self $((pct100 / 100)).$((pct100 % 100))% CPU over ${DUR}s"
