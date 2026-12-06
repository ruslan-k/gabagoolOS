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

# bootanimation draws into the same /dev/graphics/fb0 and repaints every few
# seconds, so the FiiO logo flickers over the player one frame at a time
# (measured 10 flashes in 25 s on the camera; gone once this is set).
# "stop bootanim" is the wrong tool: it blanks the panel as well.
setprop service.bootanim.exit 1
i=0
while [ "$(getprop init.svc.bootanim)" = "running" ] && [ $i -lt 20 ]; do
    sleep 0.5; i=$((i + 1))
done
echo "bootanim=$(getprop init.svc.bootanim)" >> "$LOG"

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
