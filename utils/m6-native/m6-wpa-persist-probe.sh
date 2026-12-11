#!/bin/sh
# Synthetic disabled WPA profile; no password, no SELECT/ENABLE, full rollback.
set -eu
C=/etc/m6-wpa_supplicant.conf
B=/run/m6-wpa-probe.orig
I=/run/m6-wpa-probe.id
T=/etc/.m6-wpa-probe-restore.new
D=/run/m6-wpa-probe.done
SSID_HEX=4d365f504552534953545f54455354
boot=$(cat /proc/sys/kernel/random/boot_id)
player=$(pidof libc.so)
supp=$(pidof m6-wpa_supplicant)
[ -n "$supp" ] && [ -n "$player" ] || { echo REFUSED_NO_PROCESS; exit 2; }
# the same processes must still be the ones running at the end
supp_gone() { [ "$(pidof m6-wpa_supplicant)" = "$supp" ]; }
[ -f "$C" ] && [ ! -L "$C" ] && [ -f "$B" ] && cmp "$B" "$C" || { echo REFUSED_CONFIG_CHANGED; exit 2; }
case "$(/usr/sbin/m6-wpa-state)" in
    INACTIVE|DISCONNECTED) ;;   # a running adapter sits in DISCONNECTED until a network is chosen
    *) echo REFUSED_ACTIVE_RADIO; exit 2 ;;
esac
[ ! -e "$I" ] || { echo REFUSED_OLD_PROBE; exit 2; }
rm -f "$D"
uc_was=$(/usr/sbin/m6-wpa-ctrl-scan GET update_config | tail -n 1)
case "$uc_was" in 0|1) ;; *) uc_was=0 ;; esac
raw=$(/usr/sbin/m6-wpa-ctrl-scan LIST_NETWORKS)
[ "$(printf '%s\n' "$raw" | wc -l)" -eq 2 ] || { echo REFUSED_EXISTING_NETWORK; exit 2; }
reply() { raw=$(/usr/sbin/m6-wpa-ctrl-scan "$1") || return 1; printf '%s\n' "$raw" | tail -n 1; }
expect() { got=$(reply "$1") || { echo "CTRL_ERROR: $1"; return 1; }; [ "$got" = "$2" ] || { echo "UNEXPECTED: $1 -> $got"; return 1; }; }
cleanup() {
    code=$?
    trap - EXIT HUP INT TERM
    set +e
    if [ -f "$I" ] && supp_gone; then
        id=$(cat "$I")
        case "$id" in *[!0-9]*|'') echo CLEANUP_BAD_ID;;
            *) /usr/sbin/m6-wpa-ctrl-scan "REMOVE_NETWORK $id" >/dev/null 2>&1;;
        esac
    fi
    /usr/sbin/m6-wpa-ctrl-scan "SET update_config $uc_was" >/dev/null 2>&1
    cp "$B" "$T" && chown 0:0 "$T" && chmod 0600 "$T" && cmp "$B" "$T" && mv "$T" "$C"
    restored=$?
    sync
    cmp "$B" "$C"
    matched=$?
    raw=$(/usr/sbin/m6-wpa-ctrl-scan LIST_NETWORKS)
    nets=$([ "$(printf '%s\n' "$raw" | wc -l)" -eq 2 ]; echo $?)
    pong=$(reply PING)
    if [ "$restored" -eq 0 ] && [ "$matched" -eq 0 ] && [ "$nets" -eq 0 ] &&
       [ "$pong" = PONG ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
       supp_gone && [ "$(pidof libc.so)" = "$player" ]; then
        : > "$D"
        echo "CLEANUP_OK boot=$boot player=$player supp=$supp config_sha=$(sha256sum "$C" | cut -d ' ' -f1) networks=0"
    else
        echo "CLEANUP_FAILED restored=$restored matched=$matched nets=$nets pong=$pong; watchdog pending"
        code=1
    fi
    exit "$code"
}
trap cleanup EXIT HUP INT TERM
# The independently detached watchdog must already be running before ADD_NETWORK.
W=$(cat /run/m6-wpa-probe-watchdog.pid)
kill -0 "$W" || { echo REFUSED_NO_WATCHDOG; exit 2; }
id=$(reply ADD_NETWORK) || { echo ADD_FAILED; exit 1; }
case "$id" in *[!0-9]*|'') echo BAD_ID; exit 1;; esac
printf '%s' "$id" > "$I"
expect "DISABLE_NETWORK $id" OK
expect "SET_NETWORK $id ssid $SSID_HEX" OK
expect "SET_NETWORK $id key_mgmt NONE" OK
expect "GET_NETWORK $id disabled" 1
echo "synthetic_id=$id disabled=1 credentials_used=0"
raw=$(/usr/sbin/m6-wpa-ctrl-scan LIST_NETWORKS)
[ "$(printf '%s\n' "$raw" | wc -l)" -eq 3 ] || { echo NETWORK_COUNT_NOT_ONE; exit 1; }
expect SAVE_CONFIG FAIL
cmp "$B" "$C" || { echo NEGATIVE_SAVE_MUTATED_CONFIG; exit 1; }
echo save_disabled=FAIL
expect 'SET update_config 1' OK
expect SAVE_CONFIG OK
blocks=$(grep -c '^network=' "$C" || :)
[ "$blocks" -eq 1 ] && grep -q 'disabled=1' "$C" || { echo CONFIG_NOT_SAVED; exit 1; }
echo "save_enabled=OK config_blocks=$blocks disabled=1"
expect "REMOVE_NETWORK $id" OK
rm -f "$I"
expect SAVE_CONFIG OK
blocks=$(grep -c '^network=' "$C" || :)
[ "$blocks" -eq 0 ] || { echo CLEAN_SAVE_HAS_NETWORKS; exit 1; }
expect 'SET update_config 0' OK
echo "empty_save=OK config_blocks=0"
