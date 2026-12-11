#!/bin/sh
# Secondary fail-closed guard; the p28 selector decides at 180 s first.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
sleep 210
# The selector's own marker names this boot; an /etc marker can outlive a crash.
boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
ready=$(cat /.m6-gabagool-ready 2>/dev/null)
if [ -z "$boot" ] || [ "$ready" != "$boot" ]; then
    echo 'M6 GabagoolOS: no accepted frame; disabling native default' >/dev/console
    # The selector parks when it cannot clear its default; rebooting here would
    # start the same unproven tree forever.
    if ! rm -f /etc/m6-gabagool-default || ! sync || [ -e /etc/m6-gabagool-default ]; then
        echo 'M6 guard: cannot clear the default; parked' >/dev/console
        while :; do sleep 60; done
    fi
    exec /sbin/reboot -f
fi
