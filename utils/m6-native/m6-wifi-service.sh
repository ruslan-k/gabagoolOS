#!/bin/sh
# Optional Wi-Fi service; init respawns us if the foreground supplicant exits.
set -u
existing_supplicant() {
    for proc in /proc/[0-9]*; do
        case "$(readlink "$proc/exe" 2>/dev/null)" in
            /run/m6-wpa_supplicant|/usr/sbin/m6-wpa_supplicant)
                echo "${proc##*/}"; return 0 ;;
        esac
    done
    return 1
}
if [ "${1:-}" = --check-only ]; then
    if pid=$(existing_supplicant); then
        echo "WIFI_ALREADY_RUNNING pid=$pid"
    else
        echo WIFI_NOT_RUNNING
    fi
    exit 0
fi
[ "$#" -eq 0 ] || exit 2
sleep 10                         # Bound init respawns on immediate failures.
while :; do
    if existing_supplicant >/dev/null || [ ! -d /sys/class/net/wlan0 ]; then
        sleep 10; continue
    fi
    # The player's sandbox bind-mounts this same directory and runs as gid 1023, so
    # it must be searchable by that group whatever umask the supplicant creates it with.
    mkdir -p /run/ws || { sleep 10; continue; }
    chown 0:1023 /run/ws && chmod 0775 /run/ws || { sleep 10; continue; }
    /sbin/ip link set wlan0 up || { sleep 10; continue; }
    # Hand the DHCP watcher a carrier to look for: a supplicant that dies after
    # the association and a scan that said OK while transmitting nothing are
    # both invisible in wpa_state alone.
    while ! /usr/sbin/m6-link-up wlan0; do sleep 1; done
    exec /usr/sbin/m6-wpa_supplicant -Dnl80211 -iwlan0 \
        -c/etc/m6-wpa_supplicant.conf >/run/m6-wpa-native.log 2>&1
done
