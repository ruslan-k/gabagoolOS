#!/system/bin/sh
# Start the hosted player once per boot. Blocks until the player exits (foreground is what
# keeps the container alive); leaves state/ready for the supervisor to inspect on exit.
BASE=/data/local/gabagool
STATE="$BASE/state"
PLAYER_BIN=/data/local/br/opt/gabagool/rockbox.m6
LAUNCH=/data/local/br/m6-gaba-launch
LOG="$BASE/logs/player.log"

mkdir -p "$STATE" "$BASE/logs"
[ ! -f "$LOG" ] || mv "$LOG" "$LOG.previous"
echo "start $(date)" >> "$LOG"
[ -x "$LAUNCH" ] || { echo "launcher missing" >> "$LOG"; exit 1; }
[ -f "$PLAYER_BIN" ] || { echo "player missing" >> "$LOG"; exit 1; }

# The player must own the display: stop the Android Home so two surfaces do not fight.
if [ -f "$BASE/stop-home" ]; then
    am force-stop com.android.launcher3 >> "$LOG" 2>&1
    echo "home stopped" >> "$LOG"
fi

"$LAUNCH" --keep-card >> "$LOG" 2>&1 &
PID=$!
echo "launcher pid=$PID" >> "$LOG"

# Ready = the sandbox reported its child, i.e. the player is actually running.
i=0
while [ $i -lt 40 ]; do
    if grep -q "M6_SANDBOX_CHILD=" "$LOG" 2>/dev/null && kill -0 "$PID" 2>/dev/null; then
        echo "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" > "$STATE/ready"
        echo "ready pid=$PID" >> "$LOG"
        break
    fi
    kill -0 "$PID" 2>/dev/null || { echo "launcher died before ready" >> "$LOG"; exit 1; }
    sleep 1
    i=$((i + 1))
done

wait "$PID"
RC=$?
echo "player exited rc=$RC $(date)" >> "$LOG"
exit "$RC"
