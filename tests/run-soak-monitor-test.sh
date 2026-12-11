#!/bin/bash
# The soak monitor's progress rules, driven on a host with a fake player.
#
# Three things had to be proved, because the old monitor reported the sample
# number in its progress column and scanned the whole log:
#   - a stream that advances is recorded as advancing, with real frame numbers;
#   - a stream that is RUNNING but frozen aborts instead of passing quietly;
#   - a fault line left over from an earlier run does not abort this one.
set -u
cd "$(dirname "$0")/.."
mon=utils/m6-hosted/soak-monitor.sh
[ -f "$mon" ] || { echo "FAIL: $mon missing"; exit 1; }
fail=0
chk() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: got '$2' want '$3'"; fail=1; fi; }

run_case() {   # $1 dir, $2 samples, $3 no-progress window
    SOAK_BASE="$1" SOAK_PCM="$1/pcm" SOAK_INTERVAL=1 SOAK_NO_PROGRESS="${3:-4}" \
        SOAK_MODE="${4:-playback}" \
        SOAK_BATTERY="$1/battery" SOAK_THERMAL="$1/thermal" \
        sh "$mon" "$2"
}

# ---------------------------------------------------------------- advancing
d=$(mktemp -d); mkdir -p "$d/logs"
(
    i=0
    while [ "$i" -lt 30 ]; do
        i=$((i + 1))
        echo "M6_PRESENT frames=$((i * 10))" >> "$d/logs/soak.log"
        printf 'state: RUNNING\ntstamp      : %s.5\ndelay       : 100\n' "$i" > "$d/pcm"
        sleep 0.3
    done
) & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 4 4 2>&1); rc=$?
chk "advancing stream finishes" "$(echo "$out" | grep -c '^DONE')" "1"
chk "advancing stream exit 0" "$rc" "0"
rows=$(($(wc -l < "$d/logs/soak.csv") - 1))
chk "one row per sample" "$rows" "4"
uniq_frames=$(tail -n +2 "$d/logs/soak.csv" | cut -d, -f13 | sort -u | wc -l | tr -d ' ')
chk "frames column actually changes" "$([ "$uniq_frames" -ge 3 ] && echo y || echo n)" "y"
chk "pcm state recorded" "$(sed -n 2p "$d/logs/soak.csv" | cut -d, -f10)" "RUNNING"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# ------------------------------------------------------------------- frozen
d=$(mktemp -d); mkdir -p "$d/logs"
printf 'M6_PRESENT frames=42\n' > "$d/logs/soak.log"
printf 'state: RUNNING\ntstamp      : 7.0\ndelay       : 100\n' > "$d/pcm"
sleep 30 & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 10 2 2>&1); rc=$?
chk "frozen stream aborts" "$(echo "$out" | grep -c 'no playback progress')" "1"
chk "frozen stream exits non-zero" "$([ "$rc" -ne 0 ] && echo y || echo n)" "y"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# ------------------------------------------------------- stale fault in log
d=$(mktemp -d); mkdir -p "$d/logs"
printf 'M6_PRESENT frames=1\nXRUN at hw_ptr 5\n' > "$d/logs/soak.log"   # an earlier run
(
    i=0
    while [ "$i" -lt 20 ]; do
        i=$((i + 1))
        echo "M6_PRESENT frames=$((100 + i))" >> "$d/logs/soak.log"
        printf 'state: RUNNING\ntstamp      : %s.0\ndelay       : 100\n' "$i" > "$d/pcm"
        sleep 0.3
    done
) & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 3 4 2>&1); rc=$?
chk "old XRUN does not abort a new run" "$(echo "$out" | grep -c '^DONE')" "1"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# ------------------------------------------------------------ log rotated
# A log rotated mid-run must not swallow this run's faults. The old file is big
# (so the remembered offset is big); the new one only ever holds the fault and
# never outgrows that offset, which is exactly the case a plain offset reading
# gets wrong.
d=$(mktemp -d); mkdir -p "$d/logs"
i=0
while [ "$i" -lt 60 ]; do
    echo "M6_PRESENT frames=$((1000 + i))" >> "$d/logs/soak.log"
    i=$((i + 1))
done
(
    i=0
    while [ "$i" -lt 30 ]; do
        i=$((i + 1))
        if [ "$i" -eq 3 ]; then
            mv "$d/logs/soak.log" "$d/logs/soak.log.1"
            : > "$d/logs/soak.log"
        fi
        [ "$i" -ge 4 ] && echo "XRUN at hw_ptr 900" >> "$d/logs/soak.log"
        printf 'state: RUNNING\ntstamp      : %s.0\ndelay       : 100\n' "$i" > "$d/pcm"
        sleep 0.3
    done
) & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 6 4 2>&1); rc=$?
chk "fault written after rotation still aborts" "$(echo "$out" | grep -c 'XRUN')" "1"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# ------------------------------------------------------------- pid recycled
d=$(mktemp -d); mkdir -p "$d/logs"
printf 'state: RUNNING\ntstamp      : 1.0\n' > "$d/pcm"
sleep 30 & player=$!
sleep 0.5                      # a recycled pid starts strictly later
sleep 30 & other=$!
echo "$player" > "$d/soak.pid"
( sleep 1; echo "$other" > "$d/soak.pid" ) &
out=$(run_case "$d" 10 9 2>&1)
chk "a swapped pid aborts" "$(echo "$out" | grep -cE 'recycled|gone')" "1"
# And the stranger is left alive: the monitor reports, it does not signal a
# process it never started.
if kill -0 "$other" 2>/dev/null; then echo "ok    the recycled pid was not signalled"; else echo "FAIL  the monitor killed the stranger ($other)"; fails=$((fails+1)); fi
kill $player $other 2>/dev/null; wait $player 2>/dev/null; wait $other 2>/dev/null; rm -rf "$d"

# ------------------------------------------------------------- no pcm open
d=$(mktemp -d); mkdir -p "$d/logs"
sleep 30 & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 10 2 2>&1)
chk "no PCM at all aborts" "$(echo "$out" | grep -c 'PCM never running')" "1"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# --------------------------------------------------- thermal and battery aborts
d=$(mktemp -d); mkdir -p "$d/logs" "$d/battery"
echo 80000 > "$d/thermal"; echo 50 > "$d/battery/capacity"
printf 'state: RUNNING\ntstamp      : 1.0\n' > "$d/pcm"
sleep 20 & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 6 9 2>&1)
chk "thermal abort fires" "$(echo "$out" | grep -c 'soc')" "1"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

d=$(mktemp -d); mkdir -p "$d/logs" "$d/battery"
echo 5 > "$d/battery/capacity"
printf 'state: RUNNING\ntstamp      : 1.0\n' > "$d/pcm"
sleep 20 & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 6 9 2>&1)
chk "battery abort fires" "$(echo "$out" | grep -c 'battery 5%')" "1"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# --------------------------------------------------- a second monitor is refused
d=$(mktemp -d); mkdir -p "$d/logs"
(
    i=0
    while [ "$i" -lt 40 ]; do
        i=$((i + 1))
        echo "M6_PRESENT frames=$((i * 5))" >> "$d/logs/soak.log"
        printf 'state: RUNNING\ntstamp      : %s.0\n' "$i" > "$d/pcm"
        sleep 0.3
    done
) & player=$!
echo "$player" > "$d/soak.pid"
SOAK_BASE="$d" SOAK_PCM="$d/pcm" SOAK_INTERVAL=1 SOAK_BATTERY="$d/battery" SOAK_THERMAL="$d/thermal" \
    sh "$mon" 8 > "$d/first.out" 2>&1 & first=$!
sleep 1
out=$(run_case "$d" 2 9 2>&1)
chk "second monitor refuses to start" "$(echo "$out" | grep -c 'already running as')" "1"
kill $first $player 2>/dev/null; wait $first 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# ---------------------------------------------------------------------- idle
# A player that is up and not playing is what an idle soak measures.  The
# first hour-long idle run was recorded as an abort for exactly this reason.
d=$(mktemp -d); mkdir -p "$d/logs"
printf 'state: closed\n' > "$d/pcm"
sleep 30 & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 4 2 idle 2>&1); rc=$?
chk "idle soak finished" "$(echo "$out" | grep -c '^DONE')" "1"
chk "idle soak exit 0" "$rc" "0"
chk "idle soak wrote its rows" "$(($(wc -l < "$d/logs/soak.csv") - 1))" "4"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

# ------------------------------------------- the same file, playback mode
d=$(mktemp -d); mkdir -p "$d/logs"
printf 'state: closed\n' > "$d/pcm"
sleep 30 & player=$!
echo "$player" > "$d/soak.pid"
out=$(run_case "$d" 10 2 playback 2>&1); rc=$?
chk "playback soak still aborts on a closed PCM" "$(echo "$out" | grep -c 'PCM never running')" "1"
kill $player 2>/dev/null; wait $player 2>/dev/null; rm -rf "$d"

[ "$fail" = 0 ] && echo "all ok" || echo "FAILURES"
