#!/bin/sh
# Secondary fail-closed guard; the p28 selector decides at 180 s first.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
sleep 210
# Use the same per-boot marker as the selector; an old /etc marker can survive
# a crash before the supervisor clears it.
boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
if [ -z "$boot" ] || [ "$(cat /.m6-gabagool-ready 2>/dev/null)" != "$boot" ]; then
    echo 'M6 GabagoolOS: no accepted frame; disabling native default' >/dev/console
    rm -f /etc/m6-gabagool-default
    sync
    exec /sbin/reboot -f
fi
