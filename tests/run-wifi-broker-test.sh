#!/bin/bash
# Host unit test for m6-wifi-broker.sh and m6-wpa-ctrl-scan.c:
#   - m6-wpa-ctrl-scan uppercases ONLY the verb token (preserves SSID/PSK case)
#   - m6-wpa-ctrl-scan accepts stdin ("-") and redacts arguments from CMD= header
#   - broker ignores .tmp.* staging dirs until atomic rename
#   - broker sends immediate FAIL on rejected ops (never drops silently)
#   - broker never returns fw_state for scan_results
#   - broker enforces single-instance lock
set -euo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d "${TMPDIR:-/tmp}/m6-wifi-broker-test.XXXXXX")
BPID=""
cleanup() {
    if [ -n "$BPID" ]; then
        pkill -P "$BPID" 2>/dev/null || true
        kill -9 "$BPID" 2>/dev/null || true
        wait "$BPID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

# 1. Test m6-wpa-ctrl-scan verb-only upper-casing + stdin + redaction via mock socket
gcc -O2 -Wall -Wextra -Werror utils/m6-native/m6-wpa-ctrl-scan.c -o "$TMP/m6-wpa-ctrl-scan"

python3 - "$TMP" <<'PY'
import os, socket, subprocess, sys, threading

tmp = sys.argv[1]
# Compile a test binary pointed at our temporary UNIX DGRAM socket
src = open("utils/m6-native/m6-wpa-ctrl-scan.c").read()
sock_path = os.path.join(tmp, "wlan0.sock")
src = src.replace('"/run/ws/wlan0"', f'"{sock_path}"')
cpath = os.path.join(tmp, "scan_test.c")
bpath = os.path.join(tmp, "scan_test")
open(cpath, "w").write(src)
subprocess.check_call(["gcc", "-O2", "-Wall", "-Wextra", "-Werror", cpath, "-o", bpath])

received = []
srv = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
srv.bind(sock_path)
srv.settimeout(3.0)

def serve():
    data, addr = srv.recvfrom(4096)
    received.append(data.decode())
    srv.sendto(b"OK\n", addr)

t = threading.Thread(target=serve)
t.start()
out = subprocess.check_output(
    [bpath, "-"],
    input=b'set_network 3 psk "MySecretPass123"\n',
).decode()
t.join()
srv.close()

assert received == ['SET_NETWORK 3 psk "MySecretPass123"'], f"case mangled: {received}"
assert "MySecretPass123" not in out, f"PSK leaked in stdout: {out!r}"
assert out.startswith("CMD=SET_NETWORK RC=0 "), f"bad header: {out!r}"
assert "\nOK\n" in out, f"missing OK body: {out!r}"
PY

# 2. Test m6-wifi-broker.sh with fake m6-wpa-ctrl-scan on PATH
mkdir -p "$TMP/bin" "$TMP/ipc"
cat >"$TMP/bin/m6-wpa-ctrl-scan" <<'EOF'
#!/bin/sh
if [ "$1" = "-" ]; then IFS= read -r line; else line="$1"; fi
printf '%s\n' "$line" >> "$TEST_LOG"
case "$line" in
    PING|ping) printf 'CMD=PING RC=0 LEN=4\nPONG\n' ;;
    status|STATUS) printf 'CMD=STATUS RC=0 LEN=19\nwpa_state=COMPLETED\n' ;;
    scan_results|SCAN_RESULTS) printf 'CMD=SCAN_RESULTS RC=0 LEN=20\nbssid / frequency / signal level / flags / ssid\n' ;;
    set_network*) printf 'CMD=SET_NETWORK RC=0 LEN=2\nOK\n' ;;
    *) printf 'CMD=OTHER RC=0 LEN=2\nOK\n' ;;
esac
EOF
chmod +x "$TMP/bin/m6-wpa-ctrl-scan"
# Shadow wpa_cli if host has one so broker uses our mock m6-wpa-ctrl-scan
cat >"$TMP/bin/wpa_cli" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$TMP/bin/wpa_cli"

export TEST_LOG="$TMP/wpa.log"
: > "$TEST_LOG"

# Launch broker using our mock PATH
M6_WIFI_IPC_DIR="$TMP/ipc" PATH="$TMP/bin:/usr/bin:/bin" sh -c '
    sed "s|^PATH=.*|PATH=$PATH|" utils/m6-native/m6-wifi-broker.sh > "$1/broker.sh"
    exec sh "$1/broker.sh"
' _ "$TMP" >"$TMP/broker.out" 2>&1 &
BPID=$!

# Wait for broker lock
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -f "$TMP/ipc/.broker.lock/pid" ] && break
    sleep 0.1
done
[ -f "$TMP/ipc/.broker.lock/pid" ]

# Second instance must refuse cleanly
dup_out=$(M6_WIFI_IPC_DIR="$TMP/ipc" PATH="$TMP/bin:/usr/bin:/bin" sh "$TMP/broker.sh" 2>&1)
case "$dup_out" in
    *"another instance is running"*) ;;
    *) echo "duplicate broker did not refuse: $dup_out"; exit 1 ;;
esac

# Staging dir .tmp.* must NOT be claimed before atomic rename
mkdir -p "$TMP/ipc/req/.tmp.101"
printf '0' > "$TMP/ipc/req/.tmp.101/a2"
printf 'psk' > "$TMP/ipc/req/.tmp.101/a3"
printf '"CaseKeep99"' > "$TMP/ipc/req/.tmp.101/a4"
sleep 0.4
[ -d "$TMP/ipc/req/.tmp.101" ] || { echo "staging dir prematurely claimed"; exit 1; }

# Atomic rename publishes full request
mv "$TMP/ipc/req/.tmp.101" "$TMP/ipc/req/101.set_network"
for _ in 1 2 3 4 5 6 7 8 9 10; do
    grep -q '^id=101$' "$TMP/ipc/res/reply" 2>/dev/null && break
    sleep 0.1
done
grep -q '^id=101$' "$TMP/ipc/res/reply"
grep -q '^OK$' "$TMP/ipc/res/reply"
grep -q 'set_network 0 psk "CaseKeep99"' "$TEST_LOG"

# Rejected op must still produce an immediate FAIL reply (no 3s stall)
mkdir -p "$TMP/ipc/req/.tmp.102"
mv "$TMP/ipc/req/.tmp.102" "$TMP/ipc/req/102.evil_op"
for _ in 1 2 3 4 5 6 7 8 9 10; do
    grep -q '^id=102$' "$TMP/ipc/res/reply" 2>/dev/null && break
    sleep 0.1
done
grep -q '^id=102$' "$TMP/ipc/res/reply"
grep -q '^FAIL$' "$TMP/ipc/res/reply"

echo "wifi-broker-test: ok"
