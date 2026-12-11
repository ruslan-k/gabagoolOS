#!/bin/sh
# Wi-Fi broker: the player runs in its own mount namespace, so a wpa_cli it
# started can never get its reply back (the supplicant cannot see the player's
# /tmp). The player drops a request dir "<id>.<op>" (with optional a2/a3/a4
# files holding the remaining wpa_cli argv words) into a shared rw bind and
# reads one ro reply file; this loop, outside the sandbox, is the only caller
# of wpa_cli. Allowlist of ops only, argv passed directly -- the player's
# words are never evaluated by a shell.
# The native root has the busybox tools under /usr/sbin; an Android-hosted boot
# has them under /system/bin and no /usr at all, so both must be on PATH.
# An Android-hosted session keeps the native tree under /data/local/br, which is
# where wpa_cli actually lives there; the dir is absent on a native boot.
PATH=/usr/sbin:/usr/bin:/sbin:/bin:/system/bin:/system/xbin:/data/local/br/usr/sbin:/data/local/br/bin
B=${M6_WIFI_IPC_DIR:-/data/local/gabagool/wifi-ipc}
# The control socket differs by boot mode: the native root's supplicant writes
# /run/ws, Android's own writes /data/misc/wifi/sockets. Pick the one that is
# actually there rather than assuming a mode.
if [ -S /run/ws/wlan0 ]; then CTRL=/run/ws
elif [ -S /data/misc/wifi/sockets/wlan0 ]; then CTRL=/data/misc/wifi/sockets
else CTRL=/run/ws
fi
mkdir -p "$B/req" "$B/res" || exit 1
umask 022

# One broker, not a race.  Each instance writes its pid to resp/reply and they
# overwrite each other's answers; a second instance also makes every request a
# coin flip.  The lock is a directory (atomic on every filesystem here), taken
# before the loop and released by the exit trap, and a lock whose pid is gone
# is stolen so a killed broker never wedges the next boot.
LOCK=$B/.broker.lock
take_lock() {
    if mkdir "$LOCK" 2>/dev/null; then echo $$ > "$LOCK/pid"; return 0; fi
    old=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -n "$old" ] && kill -0 "$old" 2>/dev/null && [ "$old" != "$$" ]; then
        return 1
    fi
    rm -rf "$LOCK" 2>/dev/null
    if mkdir "$LOCK" 2>/dev/null; then echo $$ > "$LOCK/pid"; return 0; fi
    return 1
}
take_lock || { echo "m6-wifi-broker: another instance is running" >&2; exit 0; }
trap 'rm -rf "$LOCK" 2>/dev/null' EXIT INT TERM

arg() { # $1=file $2=maxlen -> prints content without trailing newlines, empty on excess
    [ -f "$1" ] || return 0
    v=$(cat "$1" 2>/dev/null)
    [ "${#v}" -le "$2" ] || return 0
    printf %s "$v"
}

# True only when wpa_cli can actually reach a supplicant.  The binary exists on
# an Android-hosted boot but cannot attach (it is a musl build from the native
# root, and reports ENOENT for a socket that is there), so existence is not the
# test -- a real round trip is.
# The supplicant client.  wpa_cli is not installed in the hosted root (the
# native tree ships m6-wpa-ctrl-scan instead), so both are tried and the first
# that answers PING is used.  m6-wpa-ctrl-scan takes the command as argv and
# prints "CMD=... RC=<n> LEN=<n>" then the reply body, so its second line is
# what wpa_cli would have printed.
WPA=""
wpa_cmd() {
    case "$WPA" in
        wpa_cli) wpa_cli -p "$CTRL" -i wlan0 "$@" ;;
        *)       m6-wpa-ctrl-scan "$*" | sed '1d' ;;
    esac
}
supp_ok() {
    [ -n "$WPA" ] && return 0
    if command -v wpa_cli >/dev/null 2>&1; then
        case "$(printf 'PING\n' | timeout 2 wpa_cli -p "$CTRL" -i wlan0 2>/dev/null)" in
            PONG*) WPA=wpa_cli; return 0 ;;
        esac
    fi
    if command -v m6-wpa-ctrl-scan >/dev/null 2>&1; then
        case "$(timeout 2 m6-wpa-ctrl-scan PING 2>/dev/null)" in
            *PONG*) WPA=m6-wpa-ctrl-scan; return 0 ;;
        esac
    fi
    return 1
}

# wpa_cli status in the shape the player already parses, read from the
# framework instead of the supplicant socket.  One dumpsys, no parsing of
# anything the player must trust for safety.
fw_state() {
    d=$(dumpsys connectivity 2>/dev/null | grep 'NetworkAgentInfo' | grep 'type: WIFI' | head -1)
    [ -n "$d" ] || { printf 'wpa_state=DISCONNECTED\n'; return; }
    case "$d" in *CONNECTED/CONNECTED*) st=COMPLETED ;; *) st=DISCONNECTED ;; esac
    printf 'wpa_state=%s\n' "$st"
    ssid=$(printf %s "$d" | sed -n 's/.*extra: "\([^"]*\)".*/\1/p')
    [ -n "$ssid" ] && printf 'ssid=%s\n' "$ssid"
    # Take the first IPv4 in the LinkAddresses list: strip everything after the
    # closing bracket, then drop the leading IPv6 entry if one is there.
    la=$(printf %s "$d" | sed -n 's#.*LinkAddresses: \[\([^]]*\)\].*#\1#p' | tr ',' '\n' | grep -v ':' | head -1)
    ip=${la%%/*}
    [ -n "$ip" ] && printf 'ip_address=%s\n' "$ip"
    case "$d" in *VALIDATED*) printf 'internet=1\n' ;; *) printf 'internet=0\n' ;; esac
    case "$d" in *SignalStrength:*) rssi=$(printf %s "$d" | sed -n 's/.*SignalStrength: \(-*[0-9]*\).*/\1/p'); printf 'rssi=%s\n' "$rssi" ;; esac
}

# Saved networks, in the shape of wpa_cli list_networks: one line per network,
# "<id>\t<ssid>\t<flags>".  Read from the supplicant's own config and never the
# psk; the id is the block's own position, since Android writes no id= line.
# Uses sed, not awk: toybox here has no awk.
fw_networks() {
    sed -n 's/^[ \t]*ssid="\(.*\)"$/\1/p' /data/misc/wifi/wpa_supplicant.conf 2>/dev/null > "$B/.nets.$$" || return 0
    # `i` and `n` are pollutable here (the caller's environ leaks into a plain
    # assignment), so the counter is derived from the line number instead.
    m6wt_n=0
    while IFS= read -r m6wt_ssid; do
        m6wt_n=$((m6wt_n + 1))
        # %s, not %d: toybox printf mangles a small integer here (it printed
        # 12884901988 for 1 on the M6).
        printf '%s\t%s\t[SAVED]\n' "$m6wt_n" "$m6wt_ssid"
    done < "$B/.nets.$$"
    rm -f "$B/.nets.$$"
}

while :; do
    # A player killed mid-request leaves its dir behind; without this sweep they
    # accumulate and every later request pays for them.  toybox find has no
    # -mmin, so age is read from stat; the client's own window is 3 s.
    now=$(date +%s)
    for d in "$B"/req/*; do
        [ -d "$d" ] || continue
        t=$(stat -c %Y "$d" 2>/dev/null) || continue
        [ $((now - t)) -gt 60 ] && rm -rf "$d"
    done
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
            # Read-only queries go to the framework when the supplicant's socket
            # is not reachable from here: on an Android-hosted boot the
            # supplicant is the framework's own, and wpa_cli cannot attach to
            # it (ENOENT on a socket that exists).  Writes still need wpa_cli.
            case "$op" in
                status|scan_results)
                    if supp_ok; then wpa_cmd "$@"
                    else fw_state; fi ;;
                list_networks)
                    if supp_ok; then wpa_cmd "$@"
                    else
                        printf 'network id / ssid / bssid / flags\n'
                        fw_networks
                    fi ;;
                *)
                    if supp_ok; then wpa_cmd "$@"; else printf 'FAIL\n'; fi ;;
            esac
        } > "$B/res/.reply.tmp.$$"
        mv -f "$B/res/.reply.tmp.$$" "$B/res/reply"
    done
    sleep 1
done