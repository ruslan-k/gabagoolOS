#!/system/bin/sh
# GabagoolOS hosted supervisor.
# Rules: one attempt per boot; never restart the Android UI; never touch boot slots;
# any launch that does not reach "ready" disables autostart so the next boot is plain Android.
BASE=/data/local/gabagool
STATE="$BASE/state"
LOG="$BASE/logs/supervisor.log"
umask 077
mkdir -p "$STATE" "$BASE/logs" 2>/dev/null || exit 0
echo "$(date) supervisor start uid=$(id -u)" >> "$LOG"
[ -f "$BASE/enabled" ] || { echo "not enabled" >> "$LOG"; exit 0; }
[ -f "$BASE/disabled" ] && { echo "disabled flag present" >> "$LOG"; exit 0; }

i=0
while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
    i=$((i + 1))
    [ "$i" -lt 60 ] || break
done
[ "$(getprop sys.boot_completed)" = "1" ] || { echo "boot incomplete" >> "$LOG"; exit 0; }
# shortcut: fixed 30 s boot-settle delay; use a display readiness probe if cold boots still fail.
sleep 30
[ -f "$BASE/disabled" ] && exit 0

BOOT_ID="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
[ -n "$BOOT_ID" ] || exit 0
echo "$BOOT_ID $(date) uid=$(id -u)" >> "$STATE/boot-history.txt"

# A ready player can be powered off without a shell exit; its prior boot is healthy.
if [ -f "$STATE/starting" ] && [ "$(cat "$STATE/starting")" != "$BOOT_ID" ]; then
    if [ -f "$STATE/ready" ] && [ "$(cat "$STATE/ready")" = "$(cat "$STATE/starting")" ]; then
        rm -f "$STATE/starting" "$STATE/ready"
    else
        touch "$BASE/disabled"
        echo "previous boot did not reach ready; autostart disabled" >> "$LOG"
        exit 0
    fi
fi
if [ ! -x "$BASE/start-player.sh" ]; then
    touch "$BASE/disabled"
    echo "no start-player.sh; autostart disabled" >> "$LOG"
    exit 0
fi
mkdir "$STATE/launch-$BOOT_ID" 2>/dev/null || { echo "already launched on this boot" >> "$LOG"; exit 0; }
echo "$BOOT_ID" > "$STATE/starting"
rm -f "$STATE/ready"

echo "starting player" >> "$LOG"
"$BASE/start-player.sh" >> "$LOG" 2>&1
rc=$?
if [ -f "$STATE/ready" ] && [ "$rc" -eq 0 ]; then
    rm -f "$STATE/starting" "$STATE/ready"
    echo "player exited rc=$rc after reaching ready" >> "$LOG"
else
    touch "$BASE/disabled"
    echo "player exited rc=$rc; autostart disabled" >> "$LOG"
fi
exit 0
