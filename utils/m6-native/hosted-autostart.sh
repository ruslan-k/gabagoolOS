#!/system/bin/sh
# GabagoolOS hosted autostart, one attempt per boot.
# Keeps the Android framework up (surfaceflinger owns the DECON) but stops the
# two things that fight the player for the panel: Home and the screen timeout.
# Any failure writes the disabled flag, so the next boot is plain Android.
BASE=/data/local/gabagool
STATE="$BASE/state"
LOG="$BASE/logs/autostart.log"
PLAYER=/data/local/br/opt/gabagool/rockbox.m6
LAUNCH=/data/local/br/m6-gaba-launch
umask 077
mkdir -p "$STATE" "$BASE/logs"
echo "$(date) autostart start boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" >> "$LOG"

[ -f "$BASE/disabled" ] && { echo "disabled flag present" >> "$LOG"; exit 0; }

i=0
while [ "$(getprop sys.boot_completed)" != 1 ]; do
    sleep 2; i=$((i + 1))
    [ "$i" -lt 60 ] || { echo "boot incomplete" >> "$LOG"; exit 0; }
done
# GRAB: revisit once a real display-ready probe exists; 30 s is a guess.
sleep 30

BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
[ -n "$BOOT" ] || { echo "no boot id" >> "$LOG"; exit 0; }
mkdir -p "$STATE/launch-$BOOT" 2>/dev/null
echo "$BOOT" > "$STATE/starting"

# Previously this directory alone was the lock, so the boot stayed spent even
# after the session died. toybox `flock` is not a working lock on this image
# (it returns success while another process holds the file), so exclusion is
# the launcher's own pid plus a liveness check: alive means a session is
# running, gone means the lock is stale and may be taken again.
LOCKFILE="$STATE/launch-$BOOT/pid"
if [ -f "$LOCKFILE" ]; then
    OLD=$(cat "$LOCKFILE" 2>/dev/null)
    if [ -n "$OLD" ] && kill -0 "$OLD" 2>/dev/null; then
        echo "session $OLD still running" >> "$LOG"; exit 0
    fi
    echo "previous session $OLD gone, taking over" >> "$LOG"
fi

for f in "$LAUNCH" "$PLAYER"; do
    [ -e "$f" ] || { touch "$BASE/disabled"; echo "missing $f" >> "$LOG"; rmdir "$STATE/launch-$BOOT" 2>/dev/null; exit 0; }
done

# Home and the player both draw into the same DECON: only one may run.
am force-stop com.android.launcher3 >> "$LOG" 2>&1
# The keyguard is the other one: while it shows, the panel composites a lock
# screen over the player's DECON layer, so waking the unit gives a clock and a
# padlock instead of the player. Disable it and dismiss it once.
locksettings set-disabled true >> "$LOG" 2>&1
wm dismiss-keyguard >> "$LOG" 2>&1
settle=0
while [ "$(getprop init.svc.surfaceflinger)" != running ]; do
    sleep 1; settle=$((settle + 1))
    [ "$settle" -lt 30 ] || { touch "$BASE/disabled"; echo "no surfaceflinger" >> "$LOG"; exit 0; }
done
# Keep Android's own screen timer from powering the panel down under the player.
OLD_TIMEOUT=$(settings get system screen_off_timeout 2>/dev/null)
echo "$OLD_TIMEOUT" > "$STATE/screen_off_timeout.before"
settings put system screen_off_timeout 2147483647 >> "$LOG" 2>&1

# The only wpa_cli caller: the player is sandboxed and cannot reach the
# supplicant, so Wi-Fi goes through this broker. It must outlive autostart,
# so it is detached; it exits by itself if another one already holds the dir.
setsid /system/bin/sh "$BASE/m6-wifi-broker.sh" >> "$BASE/logs/broker.log" 2>&1 < /dev/null &

echo "starting player" >> "$LOG"
setsid "$LAUNCH" --keep-card >> "$LOG" 2>&1 < /dev/null &
# setsid forks and exits, so $! is not the launcher; take the launcher's own pid
# once it is there. Keeping autostart's pid would look dead the moment it exits.
i=0
while [ "$i" -lt 20 ]; do
    L=$(ps | grep '[m]6-gaba-launch' | sed 's/  */ /g' | cut -d' ' -f2 | head -1)
    [ -n "$L" ] && { echo "$L" > "$LOCKFILE"; break; }
    sleep 1; i=$((i + 1))
done
i=0
while [ "$i" -lt 60 ]; do
    P=$(pidof libc.so 2>/dev/null)
    if [ -n "$P" ] && grep -q "M6_PRESENT frames=1$" "$LOG" 2>/dev/null; then
        echo "$BOOT" > "$STATE/ready"
        rm -f "$STATE/starting"
        echo "ready pid=$P" >> "$LOG"
        exit 0
    fi
    sleep 1; i=$((i + 1))
done
touch "$BASE/disabled"
rm -f "$STATE/starting"
echo "no frames in 60 s; autostart disabled" >> "$LOG"
exit 0
