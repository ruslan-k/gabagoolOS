#!/bin/sh
# Independent /run rollback if the SSH experiment disappears. Never select a network.
set -u
sleep 60
[ -f /run/m6-wpa-probe.done ] && exit 0
exec >>/run/m6-wpa-probe-watchdog.log 2>&1
echo WATCHDOG_ROLLBACK
C=/etc/m6-wpa_supplicant.conf
B=/run/m6-wpa-probe.orig
I=/run/m6-wpa-probe.id
T=/etc/.m6-wpa-probe-restore.new
if [ -f "$I" ] && [ -n "$(pidof m6-wpa_supplicant)" ]; then
    id=$(cat "$I")
    case "$id" in *[!0-9]*|'') echo REFUSED_BAD_ID;;
        *) /usr/sbin/m6-wpa-ctrl-scan "REMOVE_NETWORK $id" >/dev/null 2>&1;;
    esac
fi
/usr/sbin/m6-wpa-ctrl-scan 'SET update_config 0' >/dev/null 2>&1
if cp "$B" "$T" && chown 0:0 "$T" && chmod 0600 "$T" && cmp "$B" "$T" && mv "$T" "$C"; then
    sync
    cmp "$B" "$C" && echo WATCHDOG_FILE_RESTORED || echo WATCHDOG_FILE_MISMATCH
else
    echo WATCHDOG_RESTORE_FAILED
fi
/usr/sbin/m6-wpa-ctrl-scan PING
/usr/sbin/m6-wpa-ctrl-scan LIST_NETWORKS
