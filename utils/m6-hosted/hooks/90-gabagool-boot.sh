#!/system/bin/sh
# Magisk post-fs-data.d fallback trigger for GabagoolOS hosted autostart and
# optional Dropbear SSH.
#
# On FiiO M6 (Android 7.0 FDE + Magisk v20.4), init's late_start (--service)
# can race ahead of --post-fs-data after vold decrypts /data, causing Magisk
# to skip /data/adb/service.d/* completely on that boot. post-fs-data.d always
# runs once real /data is mounted. Detach immediately with closed stdio so
# init's 40 s post-fs-data unblock gate is never blocked; both targets guard
# themselves with atomic per-boot locks so a later service.d run is a no-op.
export PATH=/system/bin:/system/xbin:/sbin:/bin:/usr/bin
BASE=/data/local/gabagool
mkdir -p "$BASE/logs"
if [ ! -f "$BASE/disabled" ] && [ -x "$BASE/autostart.sh" ]; then
    setsid /system/bin/sh "$BASE/autostart.sh" >> "$BASE/logs/autostart.hook.log" 2>&1 </dev/null &
fi
if [ -x /data/adb/service.d/40-m6-sshd.sh ]; then
    setsid /system/bin/sh /data/adb/service.d/40-m6-sshd.sh >/dev/null 2>&1 </dev/null &
fi
exit 0
