#!/system/bin/sh
# GabagoolOS hosted autostart, one attempt per boot.
# Keeps the Android framework up (surfaceflinger owns the DECON) but stops the
# two things that fight the player for the panel: Home and the screen timeout.
# Any failure writes the disabled flag, so the next boot is plain Android.
export PATH=/system/bin:/system/xbin:/sbin:/bin:/usr/bin
BASE=/data/local/gabagool
STATE="$BASE/state"
LOG="$BASE/logs/autostart.log"
PLOG="$BASE/logs/player.log"
PLAYER=/data/local/br/opt/gabagool/rockbox.m6
LAUNCH=/data/local/br/m6-gaba-launch
umask 077
mkdir -p "$STATE" "$BASE/logs"
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
echo "$(date) autostart start boot=${BOOT:-none} pid=$$" >> "$LOG"

[ -f "$BASE/disabled" ] && { echo "disabled flag present" >> "$LOG"; exit 0; }
[ -n "$BOOT" ] || { echo "no boot id" >> "$LOG"; exit 0; }

# Atomic per-boot claim: autostart.sh may be invoked from both post-fs-data.d
# (detached fallback against Magisk v20.4 FDE late_start race) and service.d.
BOOT_CLAIM="$STATE/autostart-$BOOT.lock"
if ! mkdir "$BOOT_CLAIM" 2>/dev/null; then
    sleep 1
    OLD_AUTO=$(cat "$BOOT_CLAIM/pid" 2>/dev/null)
    if [ -n "$OLD_AUTO" ] && kill -0 "$OLD_AUTO" 2>/dev/null; then
        echo "autostart already running pid=$OLD_AUTO for boot=$BOOT" >> "$LOG"
        exit 0
    fi
    if [ "$(cat "$STATE/ready" 2>/dev/null)" = "$BOOT" ]; then
        echo "boot=$BOOT already ready; skipping duplicate autostart" >> "$LOG"
        exit 0
    fi
    OLD_L=$(cat "$STATE/launch-$BOOT/pid" 2>/dev/null)
    if [ -n "$OLD_L" ] && kill -0 "$OLD_L" 2>/dev/null; then
        echo "session $OLD_L still running" >> "$LOG"
        exit 0
    fi
    echo "previous autostart ${OLD_AUTO:-none} gone, taking over" >> "$LOG"
fi
echo "$$" > "$BOOT_CLAIM/pid"

# Prune lock/state directories from previous boots.
for old_dir in "$STATE"/autostart-*.lock "$STATE"/launch-* "$STATE"/sshd-*.lock; do
    [ -d "$old_dir" ] || continue
    case "$old_dir" in
        *"-$BOOT"|*"-$BOOT.lock") ;;
        *) rm -rf "$old_dir" 2>/dev/null || true ;;
    esac
done

i=0
while [ "$(getprop sys.boot_completed)" != 1 ]; do
    sleep 2; i=$((i + 1))
    [ "$i" -lt 60 ] || { echo "boot incomplete" >> "$LOG"; exit 0; }
done
# Wait briefly for the microSD mount instead of sitting 30 s on Android Home.
i=0
while ! grep -q ' /mnt/media_rw/external_sd ' /proc/mounts 2>/dev/null && [ "$i" -lt 20 ]; do
    sleep 1; i=$((i + 1))
done
sleep 2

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

# Keep Android's own screen timer from powering the panel down under the player.
# MUST run BEFORE `stop surfaceflinger` (stopping surfaceflinger can trigger
# system_server DeadObjectException and hang `settings` for ~90 s!) and only
# once since Android persists the setting in SQLite across reboots.
if [ ! -f "$STATE/screen_off_timeout.done" ]; then
    (
        OLD_TIMEOUT=$(settings get system screen_off_timeout 2>/dev/null)
        [ -n "$OLD_TIMEOUT" ] && echo "$OLD_TIMEOUT" > "$STATE/screen_off_timeout.before"
        settings put system screen_off_timeout 2147483647 >> "$LOG" 2>&1 && \
            touch "$STATE/screen_off_timeout.done"
    ) &
    spid=$!
    si=0
    while kill -0 "$spid" 2>/dev/null && [ "$si" -lt 6 ]; do
        sleep 1; si=$((si + 1))
    done
    kill -9 "$spid" 2>/dev/null || true
fi

# Display ownership. Android and the player both submit full window
# configurations to the same DECON controller, so the last writer wins and the
# two trade the panel frame by frame (seen as a fast flicker between the Home
# screen and the player). force-stop launcher3 does not help: system_server
# starts it again, and a second Android activity takes over instead.
#
# The player must be the only submitter. `stop surfaceflinger` is the right
# tool and the framework is not involved: it is an init service, it does not
# need `am`, and the rest of Android (wpa_supplicant, the player's own IPC)
# keeps running. Restored on exit below.
stop surfaceflinger >> "$LOG" 2>&1
settle=0
while [ "$(getprop init.svc.surfaceflinger)" = running ]; do
    sleep 1; settle=$((settle + 1))
    [ "$settle" -lt 20 ] || { touch "$BASE/disabled"; echo "surfaceflinger still running after stop" >> "$LOG"; exit 0; }
done
echo "surfaceflinger stopped, the player owns the panel" >> "$LOG"
# Any exit before the player is actually ready must hand the panel back:
# leaving Android without a compositor gives a black screen and no UI.
sl_restore_display() {
    [ "$(getprop init.svc.surfaceflinger)" = stopped ] || return 0
    start surfaceflinger >> "$LOG" 2>&1
    echo "surfaceflinger restarted on exit" >> "$LOG"
}

# The only wpa_cli caller: the player is sandboxed and cannot reach the
# supplicant, so Wi-Fi goes through this broker. It must outlive autostart,
# so it is detached; it exits by itself if another one already holds the dir.
setsid /system/bin/sh "$BASE/m6-wifi-broker.sh" >> "$BASE/logs/broker.log" 2>&1 < /dev/null &

echo "starting player via start-player.sh supervisor" >> "$LOG"
# Clear stale player.log so the M6_PRESENT readiness gate below only matches
# a fresh frame from this boot, then launch start-player.sh in its own session
# so it survives autostart exit and handles rc=80 (poweroff) / rc=81 (reboot).
rm -f "$PLOG"
setsid /system/bin/sh "$BASE/start-player.sh" </dev/null >/dev/null 2>&1 &
# setsid forks and exits, so $! is not the launcher; take the launcher's own pid
# once it is there. Keeping autostart's pid would look dead the moment it exits.
i=0
while [ "$i" -lt 25 ]; do
    L=$(ps | grep '[m]6-gaba-launch' | sed 's/  */ /g' | cut -d' ' -f2 | head -1)
    [ -n "$L" ] && { echo "$L" > "$LOCKFILE"; break; }
    sleep 1; i=$((i + 1))
done
i=0
while [ "$i" -lt 60 ]; do
    P=$(pidof libc.so 2>/dev/null)
    if [ -n "$P" ] && grep -q "M6_PRESENT frames=1$" "$PLOG" 2>/dev/null; then
        echo "$BOOT" > "$STATE/ready"
        rm -f "$STATE/starting"
        echo "ready pid=$P" >> "$LOG"
        exit 0
    fi
    sleep 1; i=$((i + 1))
done
touch "$BASE/disabled"
rm -f "$STATE/starting"
sl_restore_display
echo "no frames in 60 s; autostart disabled" >> "$LOG"
exit 0
