#!/system/bin/sh
# Soak monitor for the hosted player. Samples the process every 30 s, keeps one
# CSV line per sample plus a small ring log, and stops the player exactly when
# it sees a fault. It never touches anything but the player's own pid.
#
# Limits that abort (and why):
#   lost process      -> the thing under test is gone, nothing left to measure
#   RSS > 40 MB       -> growth far past the warm baseline (~10.5 MB); OOM risk
#   threads > 12      -> a thread leak, 4 is the steady state
#   fds > 64          -> a descriptor leak, 16 is the steady state
#   XRUN in the log   -> audio broke; the soak proves nothing after that
# Every abort writes the reason to the status file before stopping the pid.

# One instance only: two monitors append to the same CSV and both act on a
# fault. flock is unusable here (Android's sh gives "Bad file descriptor" on
# `exec 9>file`), and matching /proc/*/cmdline by name caught the launching
# shell, so the monitor records its own pid and trusts only that.
SELF=/data/local/gabagool/soak-monitor.self
if [ -s "$SELF" ]; then
    other=$(cat "$SELF" 2>/dev/null)
    if [ -n "$other" ] && [ "$other" != "$$" ] && [ -d "/proc/$other" ]; then
        echo "already running as $other"; exit 0
    fi
fi
echo "$$" > "$SELF"
trap 'rm -f "$SELF"' EXIT HUP INT TERM

PID_FILE=/data/local/gabagool/soak.pid
OUT=/data/local/gabagool/logs/soak.csv
STATUS=/data/local/gabagool/logs/soak.status
MAX_SAMPLES=${1:-2880}          # 2880 * 30 s = 24 h
[ -f "$OUT" ] || echo "ts_s,pid,rss_kb,hwm_kb,threads,fds,state,progress_cs" > "$OUT"

sample=0
abort_reason=""
while [ "$sample" -lt "$MAX_SAMPLES" ]; do
    pid=$(cat "$PID_FILE" 2>/dev/null)
    if [ -z "$pid" ] || [ ! -d "/proc/$pid" ]; then
        abort_reason="process gone (pid ${pid:-none})"
        break
    fi
    st=$(sed -n 's/^State:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null)
    rss=$(sed -n 's/^VmRSS:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null | tr -d ' kB')
    hwm=$(sed -n 's/^VmHWM:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null | tr -d ' kB')
    thr=$(sed -n 's/^Threads:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null)
    fds=$(ls "/proc/$pid/fd" 2>/dev/null | wc -l | tr -d ' ')
    now=$(date +%s)
    echo "$now,$pid,$rss,$hwm,$thr,$fds,$st,$sample" >> "$OUT"

    if [ -n "$rss" ] && [ "$rss" -gt 40960 ]; then abort_reason="RSS ${rss} kB > 40 MB"; break; fi
    if [ -n "$thr" ] && [ "$thr" -gt 12 ]; then abort_reason="threads ${thr} > 12"; break; fi
    if [ -n "$fds" ] && [ "$fds" -gt 64 ]; then abort_reason="fds ${fds} > 64"; break; fi
    if grep -q "XRUN\|underrun\|M6 retire failed" /data/local/gabagool/logs/soak.log 2>/dev/null; then
        abort_reason="audio/display fault in player log"; break
    fi
    # the log belongs to the run under test: keep it bounded, 4 MB
    sz=$(wc -c < /data/local/gabagool/logs/soak.log 2>/dev/null | tr -d ' ')
    if [ -n "$sz" ] && [ "$sz" -gt 4194304 ]; then
        tail -c 1048576 /data/local/gabagool/logs/soak.log > /data/local/gabagool/logs/soak.log.tmp
        mv /data/local/gabagool/logs/soak.log.tmp /data/local/gabagool/logs/soak.log
    fi

    sample=$((sample + 1))
    sleep 30
done

if [ -n "$abort_reason" ]; then
    echo "ABORT $abort_reason at sample $sample ($(date))" > "$STATUS"
    kill "$pid" 2>/dev/null
else
    echo "DONE $sample samples ($(date))" > "$STATUS"
fi
