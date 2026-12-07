#!/system/bin/sh
# Soak monitor for the hosted player.  Samples every 30 s and stops the player
# exactly when it sees a fault.
#
# What makes a sample trustworthy, and why each part is here:
#
#   identity   A pid alone says nothing: it can be recycled under a monitor that
#              keeps measuring a stranger.  The run is pinned to boot_id, the
#              process starttime (field 22 of /proc/<pid>/stat) and the resolved
#              /proc/<pid>/exe.  Any change aborts.
#   progress   The old column held the sample number, so a player stuck on one
#              frame looked exactly like a working one.  Progress now comes from
#              two independent sources: the PCM `tstamp` (the kernel's own hw
#              pointer update) and the player's M6_PRESENT frame count.
#   liveness   Only bytes appended since the run started are scanned.  Grepping
#              the whole log finds the previous run's XRUN and calls it a fault.
#
# Limits that abort (and why):
#   identity lost     -> what follows is not the thing under test
#   RSS > 40 MB       -> far past the warm baseline (~10.5 MB); OOM risk
#   threads > 12      -> thread leak, 4 is steady state
#   fds > 64          -> descriptor leak, 16 is steady state
#   XRUN in new bytes -> audio broke; the soak proves nothing after that
#   no progress       -> PCM not RUNNING, or tstamp and frames both frozen for
#                        NO_PROGRESS_SAMPLES: the player is alive but not playing
#
# Usage: soak-monitor.sh [samples] [expected-player-path]
#        2880 samples * 30 s = 24 h; 60 = 30 min; 120 = 1 h.

# Overridable so the progress rules can be driven on a host; the device values
# are the defaults.
GAB=${SOAK_BASE:-/data/local/gabagool}
SELF=$GAB/soak-monitor.self
PID_FILE=$GAB/soak.pid
OUT=$GAB/logs/soak.csv
LOG=$GAB/logs/soak.log
STATUS=$GAB/logs/soak.status
PCM=${SOAK_PCM:-/proc/asound/card0/pcm0p/sub0/status}
INTERVAL=${SOAK_INTERVAL:-30}
MAX_SAMPLES=${1:-2880}
WANT_EXE=${2:-}
NO_PROGRESS_SAMPLES=${SOAK_NO_PROGRESS:-4}   # default: 2 min of a frozen stream

mkdir -p "$GAB/logs" 2>/dev/null
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
BOOT=${BOOT:-unknown}

# One instance.  The old file held a bare pid, and flock is unusable here
# (Android's sh gets EBADF on `exec 9>file`), so the record carries the boot_id
# too and a leftover from an earlier boot does not block this one.
if [ -s "$SELF" ]; then
    set -- $(cat "$SELF" 2>/dev/null)
    if [ -n "${1:-}" ] && [ "$1" != "$$" ] && [ -d "/proc/$1" ] && [ "${2:-}" = "$BOOT" ]; then
        echo "already running as $1"; exit 0
    fi
fi
echo "$$ $BOOT" > "$SELF"
trap 'rm -f "$SELF"' EXIT HUP INT TERM

RUN_ID="$(date +%s)-$$"
[ -f "$OUT" ] || echo "ts_s,run_id,pid,starttime,rss_kb,hwm_kb,threads,fds,cpu_pct,pcm_state,pcm_tstamp,delay,frames,battery_pct,volt_mv,temp_dc" > "$OUT"

starttime_of() {
    cut -d' ' -f22 "/proc/$1/stat" 2>/dev/null
}
now_s() { date +%s; }

sample=0
abort_reason=""
owned=1      # the pid in the file is still the process this run started
stuck=0
prev_cpu=""
prev_ts=""
prev_frames=""
log_off=0
[ -f "$LOG" ] && log_off=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')

while [ "$sample" -lt "$MAX_SAMPLES" ]; do
    pid=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$pid" ] || { abort_reason="no pid in $PID_FILE"; owned=0; break; }
    [ -d "/proc/$pid" ] || { abort_reason="process gone (pid $pid)"; owned=0; break; }

    st_now=$(starttime_of "$pid")
    [ -n "$st_now" ] || { abort_reason="process gone (pid $pid)"; owned=0; break; }
    if [ -z "${start:-}" ]; then
        start=$st_now
        exe=$(readlink "/proc/$pid/exe" 2>/dev/null)
        if [ -n "$WANT_EXE" ] && [ "$exe" != "$WANT_EXE" ]; then
            abort_reason="pid $pid runs '$exe', not '$WANT_EXE'"
            owned=0
            break
        fi
    elif [ "$st_now" != "$start" ]; then
        # The pid now belongs to somebody else. Reporting it is right; sending
        # it a signal is not - we never started that process.
        abort_reason="pid $pid recycled (starttime $start -> $st_now)"
        owned=0
        break
    fi

    read_state=$(sed -n 's/^State:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null)
    rss=$(sed -n 's/^VmRSS:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null | tr -d ' kB')
    hwm=$(sed -n 's/^VmHWM:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null | tr -d ' kB')
    thr=$(sed -n 's/^Threads:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null)
    fds=$(ls "/proc/$pid/fd" 2>/dev/null | wc -l | tr -d ' ')

    # CPU: utime+stime in ticks, as a percentage of one core over the interval.
    cpu_ticks=$(cut -d' ' -f14,15 "/proc/$pid/stat" 2>/dev/null | awk '{print $1+$2}')
    cpu_pct=""
    if [ -n "$prev_cpu" ] && [ -n "$cpu_ticks" ] && [ "$cpu_ticks" -ge "$prev_cpu" ]; then
        cpu_pct=$(( (cpu_ticks - prev_cpu) * 100 / INTERVAL ))
    fi
    prev_cpu=${cpu_ticks:-$prev_cpu}

    pcm_state="closed"; pcm_ts=""; pcm_delay=""
    if [ -r "$PCM" ]; then
        pcm_state=$(sed -n 's/^state:[[:space:]]*//p' "$PCM" 2>/dev/null)
        pcm_ts=$(sed -n 's/^tstamp[[:space:]]*:[[:space:]]*//p' "$PCM" 2>/dev/null)
        pcm_delay=$(sed -n 's/^delay[[:space:]]*:[[:space:]]*//p' "$PCM" 2>/dev/null)
        [ -n "$pcm_state" ] || pcm_state="closed"
    fi

    # Only what this run appended: the player's own word on frames, and faults.
    frames=""; fault=""
    if [ -f "$LOG" ]; then
        size=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
        if [ -n "$size" ] && [ "$size" -ge "$log_off" ]; then
            new=$(tail -c +$((log_off + 1)) "$LOG" 2>/dev/null)
            frames=$(printf '%s\n' "$new" | sed -n 's/.*M6_PRESENT frames=\([0-9]*\).*/\1/p' | tail -1)
            fault=$(printf '%s\n' "$new" | grep -m1 "XRUN\|underrun\|M6 retire failed" 2>/dev/null)
            log_off=$size
        fi
    fi
    [ -n "$frames" ] || frames=${prev_frames:-0}

    batt=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
    volt=$(cat /sys/class/power_supply/battery/voltage_now 2>/dev/null)
    temp=$(cat /sys/class/power_supply/battery/temp 2>/dev/null)
    [ -n "$volt" ] && volt=$((volt / 1000))
    [ -n "$temp" ] && temp=$((temp / 10))

    echo "$(now_s),$RUN_ID,$pid,$start,$rss,$hwm,$thr,$fds,$cpu_pct,$pcm_state,$pcm_ts,$pcm_delay,$frames,$batt,$volt,$temp" >> "$OUT"

    [ -n "$rss" ] && [ "$rss" -gt 40960 ] && { abort_reason="RSS ${rss} kB > 40 MB"; break; }
    [ -n "$thr" ] && [ "$thr" -gt 12 ] && { abort_reason="threads ${thr} > 12"; break; }
    [ -n "$fds" ] && [ "$fds" -gt 64 ] && { abort_reason="fds ${fds} > 64"; break; }
    [ -n "$fault" ] && { abort_reason="audio/display fault: $fault"; break; }

    # Progress: either the hw pointer moved or a frame went out.
    if [ "$pcm_state" = "RUNNING" ] || [ "$pcm_state" = "XOFF" ]; then
        if [ "$pcm_ts" = "$prev_ts" ] && [ "$frames" = "$prev_frames" ]; then
            stuck=$((stuck + 1))
        else
            stuck=0
        fi
        if [ "$stuck" -ge "$NO_PROGRESS_SAMPLES" ]; then
            abort_reason="no playback progress: tstamp '$pcm_ts', frames '$frames' unchanged for $((stuck * INTERVAL)) s"
            break
        fi
    else
        # Nothing has the PCM open for as long as the progress window: the
        # player is up but not playing, which a soak must not record as fine.
        stuck=$((stuck + 1))
        if [ "$stuck" -ge "$NO_PROGRESS_SAMPLES" ]; then
            abort_reason="PCM never running (state '$pcm_state') for $((stuck * INTERVAL)) s"
            break
        fi
    fi
    prev_ts=$pcm_ts
    prev_frames=$frames

    # Keep the log bounded without breaking the writer: truncating through the
    # same inode keeps the player's append fd valid, `mv` does not.
    if [ -f "$LOG" ]; then
        sz=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
        if [ -n "$sz" ] && [ "$sz" -gt 4194304 ]; then
            tail -c 1048576 "$LOG" > "$LOG.trim" 2>/dev/null &&
                cat "$LOG.trim" > "$LOG" && rm -f "$LOG.trim"
            log_off=0
        fi
    fi

    sample=$((sample + 1))
    sleep "$INTERVAL"
done

if [ -n "$abort_reason" ]; then
    echo "ABORT $abort_reason at sample $sample run $RUN_ID ($(date))" | tee "$STATUS"
    # Only the process we measured, never a recycled pid.
    [ "$owned" = 1 ] && kill "$pid" 2>/dev/null
    exit 1
fi
echo "DONE $sample samples run $RUN_ID frames ${frames:-0} ($(date))" | tee "$STATUS"
