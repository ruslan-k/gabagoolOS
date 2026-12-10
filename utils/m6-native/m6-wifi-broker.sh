#!/bin/sh
# Wi-Fi broker: the player runs in its own mount namespace, so a wpa_cli it
# started can never get its reply back (the supplicant cannot see the player's
# /tmp). The player drops a request dir "<id>.<op>" (with optional a2/a3/a4
# files holding the remaining wpa_cli argv words) into a shared rw bind and
# reads one ro reply file; this loop, outside the sandbox, is the only caller
# of wpa_cli. Allowlist of ops only, argv passed directly -- the player's
# words are never evaluated by a shell.
PATH=/usr/sbin:/usr/bin:/sbin:/bin
B=${M6_WIFI_IPC_DIR:-/data/local/gabagool/wifi-ipc}
mkdir -p "$B/req" "$B/res" || exit 1
umask 022

arg() { # $1=file $2=maxlen -> prints content without trailing newlines, empty on excess
    [ -f "$1" ] || return 0
    v=$(cat "$1" 2>/dev/null)
    [ "${#v}" -le "$2" ] || return 0
    printf %s "$v"
}

while :; do
    for p in "$B"/req/*; do
        [ -d "$p" ] || continue
        name=${p##*/}
        id=${name%%.*}
        op=${name#*.}
        case "$id" in ''|*[!0-9]*) continue ;; esac
        claim="$B/.claim.$id.$$"
        mv "$p" "$claim" 2>/dev/null || continue
        a2=$(arg "$claim/a2" 160)
        a3=$(arg "$claim/a3" 160)
        a4=$(arg "$claim/a4" 512)
        rm -rf "$claim"
        case "$op" in
            status|scan|scan_results|list_networks|disconnect|reconnect|save_config|add_network)
                set -- "$op" ;;
            select_network|remove_network)
                case "$a2" in ''|*[!0-9]*) continue ;; esac
                set -- "$op" "$a2" ;;
            enable_network)
                case "$a2" in all) ;; ''|*[!0-9]*) continue ;; esac
                set -- "$op" "$a2" ;;
            set)
                [ "$a2" = update_config ] && [ "$a3" = 1 ] || continue
                set -- set "$a2" "$a3" ;;
            set_network)
                case "$a2" in ''|*[!0-9]*) continue ;; esac
                case "$a3" in ssid|psk|key_mgmt|scan_ssid) ;; *) continue ;; esac
                [ -n "$a4" ] || continue
                set -- set_network "$a2" "$a3" "$a4" ;;
            *) continue ;;
        esac
        {
            printf 'id=%s\n' "$id"
            wpa_cli -p /run/ws -i wlan0 "$@" 2>&1
        } > "$B/res/.reply.tmp.$$"
        mv -f "$B/res/.reply.tmp.$$" "$B/res/reply"
    done
    sleep 1
done
