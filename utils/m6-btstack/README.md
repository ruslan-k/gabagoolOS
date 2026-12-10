# M6 Bluetooth: BTstack H4/A2DP experiment

Status: **working test path, not integrated into the player and not a production feature.**

The M6 kernel has no Bluetooth core (`/sys/class/bluetooth` is empty and
`/proc/kallsyms` has no `hci_register_dev`), but the SCSC BT driver exposes a
raw HCI H4 device:

```
crw------- root root 246,0 /dev/scsc_h4_0
```

A classic-only BlueKitchen BTstack build can drive it without a kernel rebuild.
On 2026-12-08 this path completed HCI initialization, Classic inquiry, SSP
pairing, A2DP source connection and an SBC stream. The host received a 441 Hz
sine with 654 DFT amplitude at 441 Hz versus 4.7 at 888.9 Hz after the
`btstack_audio_generator` phase fix. Wi-Fi stayed associated with 0% loss
during the test, though its latency remains high.

## Build

BTstack upstream commit used: `24af56ab84093374973643715688701d93047475`.

```sh
BTSTACK_DIR=$HOME/m6-build/btstack \
  ./build.sh 74:3A:F4:1D:2D:2D
```

`build.sh` expects a BTstack checkout, applies the classic-only and
audio-generator patches, installs the SCSC UART backend and the `main-scsc.c`
probe, sets the test peer address in `example/a2dp_source_demo.c`, and builds
`a2dp_source_demo` with the Bootlin musl ARM toolchain.

The resulting binary is dynamically linked against
`/lib/ld-musl-armhf.so.1`, which exists on the device.

## Device run

The Linux side of the M6 does not exist in Android's namespace: the player's
root is at `/proc/<player-pid>/root`, and that is where `/run` and the musl
loader live. `/dev` inside it is a tmpfs with no Bluetooth node, so the node must
be created once per boot or `btstack_uart_scsc` fails with `scsc open failed: 2`.

```sh
P=$(ps | grep '[l]ibc\.so' | sed 's/^[^ ]* *//' | cut -d' ' -f1 | head -1)
R=/proc/$P/root
cp /data/local/tmp/m6-bt-a2dp $R/run/m6-bt-a2dp && chmod 755 $R/run/m6-bt-a2dp
mknod $R/dev/scsc_h4_0 c 246 0 && chown bluetooth:bluetooth $R/dev/scsc_h4_0
```

`scsc open failed: 2` is `ENOENT`, not a permission problem -- check for the node
before blaming the driver.

Then run it with a console pipe inside that root. `b` connects to the address
compiled into the binary; the A2DP demo starts the stream automatically.

```sh
( sleep 10; printf b; sleep 100 ) | setsid chroot $R /run/m6-bt-a2dp > $R/run/bt.log 2>&1 &
```

Hold the speaker in pairing mode *while this starts*. A speaker that has drifted
out of pairing mode answers nothing, and the demo reports it as
`A2DP Source: Connection failed, status 0x04` -- `PAGE_TIMEOUT`, which reads like
a stack fault but is the peer not scanning. Confirm the peer independently first:
an `Inquiry` that returns `peers=0` means the speaker is not listening at all.

The HCI node is single-owner. Only one process may hold `/dev/scsc_h4_0`, and a
raw probe left running will make the next open fail with `Resource busy`.

Expected log lines:

```
hci.c: hci_init_done -> HCI_STATE_WORKING
A2DP Source: Connected to address ...
A2DP Source: Received SBC codec configuration, sampling frequency 44100
A2DP Source: Stream established ...
A2DP Source: Stream started ...
```

The probe uses `btstack_tlv_posix`, so the link key survives until `/tmp` is
cleared. It disables BLE, LE, Mesh and the MOD player; the default audio source
is the 441 Hz sine. Do not confuse this with a player feature: no PCM from the
GabagoolOS player is routed to BT yet.

## Host-side A2DP sink

The test used a Linux BlueZ host with WirePlumber. A temporary
`~/.config/wireplumber/wireplumber.conf.d/99-m6-sink.conf` enabled:

```
monitor.bluez.properties = {
  bluez5.roles = [ a2dp_sink ]
  bluez5.codecs = [ sbc ]
}
```

Then `bluetoothctl discoverable on`, `pairable on`, `trust <M6>` and
`pair <M6>`. The host created `bluez_card.40_ED_98_11_11_4D` and a
`bluez_input` stream linked to the TV monitor. Record the monitor and check for
the 441 Hz peak. The temporary host config and test pairing were removed after
the test.

## Cleanup

Kill only the exact probe process; the production player is untouched:

```sh
P=$(pidof m6-bt-a2dp); [ -n "$P" ] && kill -TERM "$P"
```

Do not leave host discoverable/pairable on or a test A2DP sink configured.
