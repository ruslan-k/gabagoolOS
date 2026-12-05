#!/bin/sh
# Root-side DHCP for the player's Wi-Fi: it cannot spawn udhcpc inside its sandbox.
# The supplicant lives in this namespace, so the lease is asked for here, only while
# wlan0 has carrier and no address. Log: /run/m6-dhcp.log
#
# Carrier, not wpa_state: on this board a supplicant can report COMPLETED while the
# link carries nothing, and a scan can answer OK while transmitting nothing.
LOG=/run/m6-dhcp.log
echo "$(date) watcher started, carrier=$(cat /sys/class/net/wlan0/carrier 2>/dev/null || echo absent)" >> "$LOG"
while :; do
    ip=$(ip -4 addr show wlan0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p')
    run=no
    for p in $(pgrep -f 'udhcpc -i wlan0' 2>/dev/null); do run=yes; break; done
    if [ -n "$ip" ]; then
        [ -f /run/m6-dhcp.had ] && [ "$(cat /run/m6-dhcp.had 2>/dev/null)" = "$ip" ] || \
            { echo "$(date) address $ip" >> "$LOG"; echo "$ip" > /run/m6-dhcp.had; }
    elif [ $run = no ] && /usr/sbin/m6-link-up wlan0; then
        echo "$(date) carrier, no address: udhcpc" >> "$LOG"
        udhcpc -i wlan0 -b -t 4 -T 3 -A 8 -s /usr/share/udhcpc/default.script >> "$LOG" 2>&1 &
    fi
    sleep 3
done
