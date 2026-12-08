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
LOCK=$GAB/soak.lock
PID_FILE=$GAB/soak.pid
OUT=$GAB/logs/soak.csv
LOG=$GAB/logs/soak.log
STATUS=$GAB/logs/soak.status
PCM=${SOAK_PCM:-/proc/asound/card0/pcm0p/sub0/status}
INTERVAL=${SOAK_INTERVAL:-30}
MAX_SAMPLES=${1:-2880}
WANT_EXE=${2:-}
NO_PROGRESS_SAMPLES=${SOAK_NO_PROGRESS:-4}   # default: 2 min of a frozen stream
# idle: the player is up and not playing on purpose.  A soak of that records
# resources; expecting PCM progress there aborts a run that is going fine.
MODE=${SOAK_MODE:-playback}
BAT=${SOAK_BATTERY:-/sys/class/power_supply/battery}
THERMAL=${SOAK_THERMAL:-/sys/class/thermal/thermal_zone1/temp}
HZ=${SOAK_CLK_TCK:-$(getconf CLK_TCK 2>/dev/null || echo 100)}

mkdir -p "$GAB/logs" 2>/dev/null
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
BOOT=${BOOT:-unknown}

# One instance, claimed atomically with mkdir: two monitors started at the
# same moment cannot both win the way they could with "read, then write".
# flock is unusable on Android's sh (EBADF on `exec 9>file`).  The owner record
# carries the boot_id, so a leftover from an earlier boot does not block this.
if ! mkdir "$LOCK" 2>/dev/null; then
    set -- $(cat "$LOCK/owner" 2>/dev/null)
    if [ -n "${1:-}" ] && [ -d "/proc/$1" ] && [ "${2:-}" = "$BOOT" ]; then
        echo "already running as $1"; exit 0
    fi
    rm -rf "$LOCK" 2>/dev/null
    mkdir "$LOCK" 2>/dev/null || { echo "cannot take $LOCK"; exit 1; }
fi
echo "$$ $BOOT" > "$LOCK/owner"
trap 'rm -rf "$LOCK"' EXIT HUP INT TERM

RUN_ID="$(date +%s)-$$"
[ -f "$OUT" ] || echo "ts_s,run_id,pid,starttime,rss_kb,hwm_kb,threads,fds,cpu_pct,pcm_state,pcm_tstamp,delay,frames,battery_pct,volt_mv,temp_dc,hw_ptr" > "$OUT"

starttime_of() {   # field 22, counted after "pid (comm)": comm may hold spaces
    st=$(cat "/proc/$1/stat" 2>/dev/null) || return 0
    set -- ${st##*) }; shift 18
    echo "${2-}"       # ${20} is "$2" + "0" in Android's sh
}
now_s() { date +%s; }

sample=0
abort_reason=""
owned=1      # the pid in the file is still the process this run started
stuck=0
prev_cpu=""
prev_ts=""
prev_frames=""
prev_ptr=""
prev_time=$(now_s)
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

    # CPU: utime+stime in ticks over the time that actually passed, with the
    # kernel's own CLK_TCK.  No awk: the M6 shell has none.
    cpu_ticks=""
    pst=$(cat "/proc/$pid/stat" 2>/dev/null)
    if [ -n "$pst" ]; then set -- ${pst##*) }; shift 9; cpu_ticks=$(( ${3} + ${4} )); fi
    ts_now=$(now_s)
    dt=$(( ts_now - prev_time ))
    cpu_pct=""
    if [ -n "$prev_cpu" ] && [ -n "$cpu_ticks" ] && [ "$cpu_ticks" -ge "$prev_cpu" ] && [ "$dt" -gt 0 ]; then
        cpu_pct=$(( (cpu_ticks - prev_cpu) * 100 / (HZ * dt) ))
    fi
    prev_cpu=${cpu_ticks:-$prev_cpu}
    prev_time=$ts_now

    pcm_state="closed"; pcm_ts=""; pcm_delay=""; pcm_ptr=""
    if [ -r "$PCM" ]; then
        pcm_state=$(sed -n 's/^state:[[:space:]]*//p' "$PCM" 2>/dev/null)
        pcm_ts=$(sed -n 's/^tstamp[[:space:]]*:[[:space:]]*//p' "$PCM" 2>/dev/null)
        pcm_delay=$(sed -n 's/^delay[[:space:]]*:[[:space:]]*//p' "$PCM" 2>/dev/null)
        pcm_ptr=$(sed -n 's/^hw_ptr[[:space:]]*:[[:space:]]*//p' "$PCM" 2>/dev/null)
        [ -n "$pcm_state" ] || pcm_state="closed"
    fi

    # Only what this run appended: the player's own word on frames, and faults.
    frames=""; fault=""
    if [ -f "$LOG" ]; then
        size=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
        # A rotated or truncated log is shorter than where we were reading: start
        # again from the top instead of ignoring everything until it grows back
        # past the old offset, which would drop this run's faults on the floor.
        if [ -n "$size" ] && [ "$size" -lt "$log_off" ]; then
            log_off=0
        fi
        if [ -n "$size" ] && [ "$size" -ge "$log_off" ]; then
            new=$(tail -c +$((log_off + 1)) "$LOG" 2>/dev/null)
            frames=$(printf '%s\n' "$new" | sed -n 's/.*M6_PRESENT frames=\([0-9]*\).*/\1/p' | tail -n 1)
            fault=$(printf '%s\n' "$new" | grep -m1 "XRUN\|underrun\|M6 retire failed" 2>/dev/null)
            log_off=$size
        fi
    fi
    [ -n "$frames" ] || frames=${prev_frames:-}   # missing telemetry stays missing

    batt=$(cat "$BAT/capacity" 2>/dev/null)
    volt=$(cat "$BAT/voltage_now" 2>/dev/null)
    temp=$(cat "$BAT/temp" 2>/dev/null)
    tz=$(cat "$THERMAL" 2>/dev/null)
    [ -n "$volt" ] && volt=$((volt / 1000))
    [ -n "$temp" ] && temp=$((temp / 10))

    echo "$(now_s),$RUN_ID,$pid,$start,$rss,$hwm,$thr,$fds,$cpu_pct,$pcm_state,$pcm_ts,$pcm_delay,$frames,$batt,$volt,$temp,$pcm_ptr" >> "$OUT"

    [ -n "$rss" ] && [ "$rss" -gt 40960 ] && { abort_reason="RSS ${rss} kB > 40 MB"; break; }
    [ -n "$thr" ] && [ "$thr" -gt 12 ] && { abort_reason="threads ${thr} > 12"; break; }
    [ -n "$fds" ] && [ "$fds" -gt 64 ] && { abort_reason="fds ${fds} > 64"; break; }
    [ -n "$fault" ] && { abort_reason="audio/display fault: $fault"; break; }
    [ -n "$batt" ] && [ "$batt" -le 10 ] 2>/dev/null && { abort_reason="battery ${batt}% <= 10%"; break; }
    [ -n "$temp" ] && [ "$temp" -ge 450 ] 2>/dev/null && { abort_reason="battery ${temp} deci-C >= 45 C"; break; }
    [ -n "$tz" ]   && [ "$tz" -ge 75000 ] 2>/dev/null && { abort_reason="soc ${tz} mC >= 75 C"; break; }

    # Progress: either the hw pointer moved or a frame went out.
    if [ "$MODE" = "idle" ]; then
        stuck=0
    elif [ "$pcm_state" = "RUNNING" ] || [ "$pcm_state" = "XOFF" ]; then
        moved=0
        [ -n "$pcm_ptr" ] && [ "$pcm_ptr" != "$prev_ptr" ] && moved=1
        [ -n "$pcm_ts" ] && [ "$pcm_ts" != "$prev_ts" ] && moved=1
        [ -n "$frames" ] && [ "$frames" != "$prev_frames" ] && moved=1
        if [ "$moved" = 1 ]; then stuck=0; else stuck=$((stuck + 1)); fi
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
    prev_ptr=$pcm_ptr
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
echo "DONE $sample samples run $RUN_ID frames ${frames:-?} ($(date))" | tee "$STATUS"
