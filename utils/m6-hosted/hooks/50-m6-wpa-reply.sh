#!/system/bin/sh
# Installed by the GabagoolOS M6 tooling: wpa_supplicant's replies to a
# magisk-domain client only. One class, one rule; no other relaxation.
/system/bin/magiskpolicy --live "allow wpa magisk unix_dgram_socket { sendto }" >/dev/null 2>&1
exit 0
