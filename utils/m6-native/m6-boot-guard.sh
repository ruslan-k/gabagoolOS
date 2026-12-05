#!/bin/sh
# Secondary fail-closed guard; the p28 selector decides at 180 s first.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
sleep 210
if [ "$(cat /etc/m6-boot-accepted 2>/dev/null)" != 1 ] && test ! -e /run/m6-boot-accepted; then
    echo 'M6 GabagoolOS: no accepted frame; disabling native default' >/dev/console
    rm -f /etc/m6-gabagool-default
    sync
    exec /sbin/reboot -f
fi
