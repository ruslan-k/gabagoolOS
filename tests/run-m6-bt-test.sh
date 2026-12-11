#!/bin/bash
# Unit test for FiiO M6 Bluetooth supervisor (m6_bt.c):
#   - zero-wakeup invariant: m6_bt_poll() returns false in OFF
#   - log parser does not false-fail on "btstack_uart_scsc.c"
#   - state transitions STARTING -> IDLE -> CONNECTING -> STREAMING
#   - connect switches peer MAC + reaps previous child cleanly
#   - disconnect sends SIGUSR1 without killing child
#   - stop kills + reaps child and unlinks PCM FIFO
set -euo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d "${TMPDIR:-/tmp}/m6-bt-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# Fake BTstack binary that logs realistic lines, records argv, and handles SIGUSR1.
cat >"$TMP/fake-bt" <<'EOF'
#!/bin/sh
echo "ARGV:$*"
echo "btstack_uart_scsc.c.97: scsc h4 open fd 9"
echo "BTstack up and running on 22:22:F5:CA:0C:8C."
echo "b - Create A2DP Source connection to addr 50:5E:5C:2D:4C:02, cid 0x01."
echo "A2DP Source: Stream started."
trap 'echo "M6_HANGUP"' USR1
trap 'exit 0' TERM INT
while :; do
    sleep 1 &
    wait $! 2>/dev/null || true
done
EOF
chmod +x "$TMP/fake-bt"
mkdir -p "$TMP/req"
: > "$TMP/fake-hci"

cat >"$TMP/test_m6_bt.c" <<'EOF'
#include "m6_bt.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static void wait_state(enum m6_bt_state want)
{
    for (int i = 0; i < 60; i++) {
        m6_bt_poll();
        if (m6_bt_get() == want) return;
        usleep(50000);
    }
    fprintf(stderr, "timeout waiting for state %d, got %d (%s)\n",
            (int)want, (int)m6_bt_get(), m6_bt_text());
    assert(0);
}

int main(void)
{
    struct stat st;
    char peer[18];

    /* 1. Zero-wakeup invariant when OFF */
    assert(m6_bt_get() == M6_BT_OFF);
    assert(m6_bt_poll() == false);

    /* 2. Start reaches STREAMING without false M6_BT_FAILED on "scsc" line */
    assert(m6_bt_start() == true);
    assert(stat(BT_PCM_FIFO, &st) == 0 && S_ISFIFO(st.st_mode));
    wait_state(M6_BT_STREAMING);
    assert(m6_bt_poll() == true);

    /* 3. Connect switches peer MAC, passes argv, reaps old child */
    assert(m6_bt_connect("AA:BB:CC:DD:EE:FF") == true);
    assert(m6_bt_peer(peer) == true);
    assert(strcmp(peer, "AA:BB:CC:DD:EE:FF") == 0);
    wait_state(M6_BT_STREAMING);

    /* Verify argv in log contains the peer MAC */
    FILE *f = fopen(BT_LOG_PATH, "r");
    assert(f != NULL);
    char buf[4096];
    size_t n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = '\0';
    assert(strstr(buf, "AA:BB:CC:DD:EE:FF") != NULL);

    /* 4. Disconnect signals SIGUSR1, moves to IDLE, keeps stack alive */
    assert(m6_bt_disconnect() == true);
    assert(m6_bt_get() == M6_BT_IDLE);
    assert(m6_bt_poll() == true);

    /* 5. Stop kills + reaps child, unlinks FIFO, poll returns false */
    m6_bt_stop();
    assert(m6_bt_get() == M6_BT_OFF);
    assert(stat(BT_PCM_FIFO, &st) != 0);
    assert(m6_bt_poll() == false);

    /* 6. Forget clears peer file */
    assert(m6_bt_forget(NULL) == true);
    assert(m6_bt_peer(peer) == false);

    printf("m6-bt-test: ok\n");
    return 0;
}
EOF

gcc -O2 -Wall -Wextra -Werror -pthread \
    -Ifirmware/target/hosted/fiio/fiio_m6 \
    -DBT_STACK_PATH="\"$TMP/fake-bt\"" \
    -DBT_PCM_FIFO="\"$TMP/m6-bt-pcm\"" \
    -DBT_LOG_PATH="\"$TMP/m6-bt.log\"" \
    -DBT_STATE_PATH="\"$TMP/m6-bt.state\"" \
    -DBT_PEER_FILE="\"$TMP/m6-bt-peer\"" \
    -DBT_REQ_DIR="\"$TMP/req\"" \
    -DBT_HCI_NODE="\"$TMP/fake-hci\"" \
    firmware/target/hosted/fiio/fiio_m6/m6_bt.c \
    "$TMP/test_m6_bt.c" \
    -o "$TMP/test_m6_bt"

"$TMP/test_m6_bt"
