# GabagoolOS for FiiO M6

**GabagoolOS 1.5 ("Santa's In Town")** ported to the **FiiO M6** portable audio player (Exynos 7270, 480×800 DSI display, ESS ES9018Q2C DAC, SCSC Wi-Fi/Bluetooth).

> **Target device notice:** This repository (`ruslan-k/gabagoolOS`, active branch `sync/1.5-m6`) is the **FiiO M6 port** of GabagoolOS. **Do not download or flash HiBy R1 `.upt` firmware images on a FiiO M6.** M6 builds and releases live exclusively at [ruslan-k/gabagoolOS/releases](https://github.com/ruslan-k/gabagoolOS/releases).

## Current Status

| Area | Status | Notes |
|---|---|---|
| Core UI & Upstream 1.5 | Verified on hardware | 480×800 LVGL UI, Album Shuffle, Cover Flow, Playroom, library/search, playlists, touchscreen + physical buttons (`FiiO M6 · Santa's In Town`) |
| Performance & Frame Pacing | Verified on hardware | 60 Hz DSI vsync (`p50 = 16 ms`, `p95 = 17 ms`, `retire_avg = 1.69 ms`), 0 periodic UI stalls via seccomp `ENOSYS` filter for Linux 3.18 `statx`/`*_time64` probes; cold track start ~1.0–1.2 s, track switch ~210–320 ms |
| Analog Audio (3.5 mm) | Verified on hardware | MP3 (44.1/48 kHz), FLAC, M4A/ALAC, Ogg Vorbis; seek/volume mapping, 0 PCM underruns |
| Bluetooth Audio (A2DP) | Verified on hardware | `m6_bt` supervisor, zero-wakeup OFF state, PCM tap gated on active Bluetooth, runtime peer switching (`connect`/`disconnect`/`off`), 0 orphans/zombies. Backend binary built locally due to BTstack licence (see [Known Limitations](#known-limitations)) |
| Wi-Fi & Network | Verified on hardware | `m6-wifi-broker.sh` + `m6-wpa-ctrl-scan` stdin IPC, non-blocking UI scan/status/on/off/reconnect, DHCP, SSH over Wi-Fi (port 2222) |
| Battery Telemetry & Profiling | Optimized & measured | Unplugged mid-SOC matrix (`8263f254` vs `401fec94`): DECON `FB_BLANK_POWERDOWN` (`dsim=0`), ES9018 idle shutdown (`pcm=closed`), 4 Hz dark loop, adaptive Wi-Fi broker. Screen-off idle **−136 → −54 mA (−60%)**; screen-off Wi-Fi-off playback **−126 → −64 mA (−49%)**; lit playback **−207 / −227 / −319 mA** at 25 / 50 / 100% brightness. Multi-hour soak & inline ammeter (`M6-B1b`) still needed for final endurance hours and fine <10 mA deltas |
| Stock Unrooted Installer | Blocked (`M6-I1`) | Current install/update workflow targets prepared rooted M6 units with `/data/local/br`. No one-click unrooted stock installer yet |

## Real FiiO M6 Screenshots

Captured directly on a FiiO M6 running GabagoolOS 1.5 (`480×800`, no mock-ups):

<p align="center">
  <img src="assets/m6/home.png" width="180" alt="GabagoolOS 1.5 Home screen on FiiO M6">
  <img src="assets/m6/nowplaying.png" width="180" alt="Now Playing screen on FiiO M6">
  <img src="assets/m6/library.png" width="180" alt="Music Library screen on FiiO M6">
  <img src="assets/m6/bluetooth.png" width="180" alt="Bluetooth settings on FiiO M6">
  <img src="assets/m6/settings.png" width="180" alt="Settings screen showing FiiO M6 on GabagoolOS 1.5">
</p>

## Verified Functionality

- **Music playback & library:** MP3 (44.1 kHz & 48 kHz), FLAC, M4A/ALAC, Ogg Vorbis, database incremental scan (~240 ms), tag/metadata parsing, seek, Album Shuffle, playlists, Cover Flow, album art caching.
- **Hardware integration:** Direct Exynos DSI/DECON display rendering (`p50 = 16 ms`, `p95 = 17 ms`), touchscreen + physical Play/Pause, Next/Prev, Power, and Volume buttons, ALSA analog output (`card 0`).
- **Sandboxed launcher (`m6-gaba-launch`):** Isolated mount/PID namespace, `PR_SET_NO_NEW_PRIVS`, `SECCOMP_MODE_FILTER` (`ENOSYS` for Linux 3.18 unsupported ARM32 syscalls `>=387`), non-root `media_rw` playback access, automatic candidate rollback (`--keep-card`), verified zero zombies across repeated sessions.
- **Bluetooth A2DP:** Managed child supervisor (`m6_bt.c`), raw SCSC H4 transport (`/dev/scsc_h4_0`), persistent TLV pairing store, runtime peer selection, disconnect (`SIGUSR1`) keeping stack alive, clean teardown on BT Off and player exit, PCM tap completely inactive when Bluetooth is Off.
- **Wi-Fi:** Single-instance host broker (`m6-wifi-broker.sh`), atomic request publication, `stdin`-only credential passing to `m6-wpa-ctrl-scan` (no PSK in `argv`/cmdline), background worker scans (zero UI stalls), disconnect/reconnect/saved networks, DHCP, persistent Wi-Fi while screen is off for SSH diagnostics.
- **Cold boot & autostart:** Hosted autostart via Magisk `service.d` with `M6_PRESENT` readiness gate and automatic fallback to stock FiiO Android if startup fails.

## Known Limitations

- **Requires a prepared (rooted) FiiO M6:** There is currently no standalone installer for an unmodified, unrooted stock FiiO M6. The stock `/cache` partition has only ~29 MiB free, so the hosted runtime lives on `/data/local/br` (~479 MiB root tree; `/data` has ~650 MiB free). Kernel, bootloader, DTB, recovery, and `p28` are **never** modified.
- **Bluetooth backend distribution (licensing):** `m6-bt-a2dp` links BlueKitchen BTstack, whose licence includes a non-commercial restriction (BSD-3 + clause 4) incompatible with GPLv2+. Therefore, `m6-bt-a2dp` is **excluded** from GPLv2+ release archives and must be built locally from upstream BTstack source. See [`NOTICE.md`](NOTICE.md) and [`docs/m6/BLUETOOTH_LICENCE.md`](docs/m6/BLUETOOTH_LICENCE.md).
- **SELinux rule for Wi-Fi broker:** On stock FiiO Android SELinux (`Enforcing`), `wpa_supplicant` (`u:r:wpa:s0`) needs one narrow Magisk policy rule (`allow wpa magisk unix_dgram_socket { sendto }`) installed via `/data/adb/post-fs-data.d/50-m6-wpa-reply.sh` so the broker receives replies while SELinux stays `Enforcing`.
- **Battery endurance & fine power ranking:** Unplugged mid-SOC measurements (`docs/m6/POWER_PROFILE.md`) verify major reductions from DECON `FB_BLANK_POWERDOWN`, ES9018 idle shutdown, 4 Hz dark polling, and adaptive Wi-Fi broker polling (screen-off idle −136 → −54 mA, screen-off Wi-Fi-off playback −126 → −64 mA, lit playback −207 / −227 / −319 mA at 25 / 50 / 100%). Fine <10 mA per-codec/EQ deltas remain within `sec-fuelgauge` noise (`M6-B1b` needs an inline ammeter), and multi-hour real-time endurance verification on the promoted build is still pending.
- **Wi-Fi + Bluetooth coexistence:** Both share the SCSC combo radio; simultaneous streaming coexistence has not yet been profiled.
- **Stable release policy:** Only verified stable releases are published under GitHub Releases. Candidate builds (`make-candidate.sh`) are for testing and carry `stable_gate: unverified` in `MANIFEST.txt`.

## Download, Installation, Update & Recovery

> Full step-by-step instructions live in [`docs/m6/INSTALL.md`](docs/m6/INSTALL.md) and [`docs/m6/RECOVERY.md`](docs/m6/RECOVERY.md).

### 1. Downloads (FiiO M6 only)

- Releases (stable only, once gated): [https://github.com/ruslan-k/gabagoolOS/releases](https://github.com/ruslan-k/gabagoolOS/releases)
- Active development branch: `sync/1.5-m6`

Verify every archive before copying to the device:

```sh
sha256sum -c SHA256SUMS
```

### 2. Preflight check

Before installing or updating on a prepared FiiO M6 connected over ADB:

```sh
bash utils/m6-native/m6-install-preflight.sh --device <adb-serial> --updating
```

This checks device identity, root/chroot presence, free space on `/data`, and safety invariants without modifying the player.

### 3. Updating an existing prepared FiiO M6

Use the guarded updater (`m6-update.sh`), which pushes a candidate binary, verifies SHA-256, runs a timed candidate soak via `m6-gaba-launch`, and automatically rolls back to the previous verified binary if the candidate fails:

```sh
bash utils/m6-native/m6-update.sh --device <adb-serial> --player /path/to/rockbox.m6
```

To deploy updated host scripts (`hosted-autostart.sh`, `m6-wifi-broker.sh`, `m6-gaba-launch`, `m6-wpa-ctrl-scan`) with backups and checksums, see [`docs/m6/INSTALL.md`](docs/m6/INSTALL.md) and `utils/m6-native/deploy/deploy.sh`.

### 4. Uninstalling & Recovery

GabagoolOS for FiiO M6 runs in userspace on `/data/local/` and does **not** touch the kernel, bootloader, DTB, recovery, or stock `/system` firmware.

- **Temporary return to stock Android:** Create `/data/local/gabagool/disabled` and reboot; the FiiO M6 boots directly into stock FiiO Music.
- **Automatic boot recovery:** If `hosted-autostart.sh` fails to confirm `M6_PRESENT frames>=1` within the startup timeout, it automatically disables autostart and restarts Android `surfaceflinger`.
- **Full recovery & uninstall procedures:** See [`docs/m6/INSTALL.md`](docs/m6/INSTALL.md) and [`docs/m6/RECOVERY.md`](docs/m6/RECOVERY.md).

### Troubleshooting

- **Player fails to start or falls back to Android:** Check `/data/local/gabagool/logs/` and `/data/m6-session-log`. Ensure `/data/local/br/opt/gabagool/rockbox.m6` and `/data/local/br/m6-gaba-launch` are owned by `0:0` and mode `0755`.
- **Wi-Fi scan/connect unresponsive:** Verify a single `m6-wifi-broker.sh` instance is running (`/data/local/gabagool/wifi-ipc/.broker.lock/pid`), confirm `/data/adb/post-fs-data.d/50-m6-wpa-reply.sh` is active, and inspect `/data/local/gabagool/logs/broker.log`.
- **Bluetooth toggle does not stream:** Confirm `/data/local/br/usr/data/m6-bt-a2dp` (locally built) exists and `/dev/scsc_h4_0` is present.

## Building from Source

```sh
# Simulator (host x86_64)
mkdir -p sim-build && cd sim-build
../tools/configure --target=fiio_m6 --type=S
make -j$(nproc)

# Run full host & simulator test suite
cd ..
bash tests/run-all-host-tests.sh
```

For ARM cross-compilation with the FiiO M6 musl Buildroot toolchain (`arm-buildroot-linux-musleabihf-gcc`), see [`docs/m6/INSTALL.md`](docs/m6/INSTALL.md) and [`docs/m6/BUILD.md`](docs/m6/BUILD.md).

## Credits & Upstream Projects

GabagoolOS for FiiO M6 is built on the work of the upstream projects and contributors below:

- **GabagoolOS (original project):** [https://github.com/SmallGaps/gabagoolOS](https://github.com/SmallGaps/gabagoolOS) · [https://smallgaps.github.io/gabagoolOS/](https://smallgaps.github.io/gabagoolOS/) — created by **SmallGaps** / **sloppyjoo** and upstream contributors.
- **Rockbox:** [https://www.rockbox.org/](https://www.rockbox.org/) — audio engine, codecs, database, and playback core.
- **LVGL:** [https://lvgl.io](https://lvgl.io) — embedded UI framework.
- **Upstream contributors:** Thanks to SmallGaps, sloppyjoo, Rockbox developers, WillNHT, bahusoid, and all upstream contributors.

## Licence & Copyright

GabagoolOS is free software distributed under the **GNU General Public License v2 or later (GPLv2+)** — see [`LICENSE`](LICENSE) for the full licence text and original copyright notices, and [`NOTICE.md`](NOTICE.md) for third-party component notices and the separate Bluetooth backend build policy.

<p align="center">
  <sub>Community port for FiiO M6. Not affiliated with FiiO, HiBy, HBO, or <i>The Sopranos</i>.<br>
  Installing custom software is at your own risk.</sub>
</p>
