# Installing, Updating, and Uninstalling GabagoolOS on FiiO M6

> **Important:** GabagoolOS for FiiO M6 runs in userspace under `/data/local/` inside an isolated sandbox (`m6-gaba-launch`). It **never** flashes or modifies the FiiO M6 kernel, bootloader, DTB, recovery, `p28`, or `/system` firmware partitions.

## Current Scope & Stock-Device Status

- **Supported today (prepared rooted M6):** FiiO M6 running stock firmware with Magisk root (`su`), ADB or SSH access, and the prepared Buildroot musl chroot at `/data/local/br` (~479 MiB unpacked on `/data`, which has ~650 MiB free).
- **Not yet available (unrooted stock M6 clean install — `M6-I1`):** There is no automated installer for an unmodified, unrooted stock FiiO M6 yet. The stock `/cache` partition has only **~29 MiB free** and cannot hold the runtime rootfs; a verified stock-device onboarding flow is tracked under `M6-I1` in `docs/m6/BACKLOG.md`.
- **Never use HiBy R1 `.upt` packages** on a FiiO M6.

## 1. Preflight Check (Read-Only)

Connect the FiiO M6 over USB with ADB enabled and run the preflight checker first:

```sh
bash utils/m6-native/m6-install-preflight.sh --device <adb-serial> --updating
```

Verify that:
- Device reports FiiO M6 (`ro.product.model`) and working `su`.
- `/data/local/br` exists and `/data` has sufficient free space (at least 267 MiB free for staging/updates; `--updating` checks the hosted `/data` update path).
- Without `--updating`, preflight checks `/cache` for native clean-install staging and fails closed on stock ~29 MiB `/cache`.

## 2. Updating the Player Binary Safely (`m6-update.sh`)

`m6-update.sh` never overwrites the working player blindly. It:
1. Verifies the local artifact and SHA-256.
2. Backs up `/data/local/br/opt/gabagool/rockbox.m6` to `.bak`.
3. Stages the new binary as a root-owned candidate and runs a timed sandboxed soak via `m6-gaba-launch --keep-card`.
4. Promotes the binary atomically only if `M6_PRESENT frames>=1` succeeds and the player exits cleanly; otherwise restores the backup automatically.

```sh
bash utils/m6-native/m6-update.sh \
    --device <adb-serial> \
    --player /path/to/rockbox.m6
```

## 3. Deploying Launcher & Host Runtime Scripts

Full hosted runtime components on a prepared M6:

| Component | Device path | Owner / Mode | Purpose |
|---|---|---|---|
| Player binary | `/data/local/br/opt/gabagool/rockbox.m6` | `0:0` `0755` | GabagoolOS 1.5 Rockbox/LVGL player |
| Sandbox launcher | `/data/local/br/m6-gaba-launch` | `0:0` `0755` | Mount/PID namespace, `NO_NEW_PRIVS`, Linux 3.18 seccomp `ENOSYS` filter |
| Wi-Fi broker | `/data/local/gabagool/m6-wifi-broker.sh` | `0:0` `0755` | Single-instance host IPC broker (`/data/local/gabagool/wifi-ipc/`) |
| Wi-Fi ctrl helper | `/data/local/br/usr/sbin/m6-wpa-ctrl-scan` | `0:0` `0755` | `stdin`-based `wpa_supplicant` client (no PSK in `argv`) |
| Wi-Fi SELinux rule | `/data/adb/post-fs-data.d/50-m6-wpa-reply.sh` | `0:0` `0755` | Narrow `allow wpa magisk unix_dgram_socket { sendto }` (`Enforcing` preserved) |
| SSH over Wi-Fi | `/data/adb/service.d/40-m6-sshd.service.sh` | `0:0` `0755` | Key-only Dropbear on port 2222 inside `/data/local/br` |
| Cold-boot hook | `/data/adb/service.d/99-gabagool-autostart.sh` | `0:0` `0755` | Launches hosted session and falls back to Android on failure |
| Bluetooth backend *(optional, local build)* | `/data/local/br/usr/data/m6-bt-a2dp` | `0:0` `0755` | Locally compiled BTstack A2DP source (not bundled in GPL releases) |

Always back up each target before replacing it (`cp -p <dst> <dst>.bak`), set `chown 0:0 && chmod 755`, atomically `mv -f`, and confirm with `sha256sum`:

```sh
# Dry-run host deployment check
bash utils/m6-native/deploy/deploy.sh --dry-run
```

> **Note on `/data/adb/service.d/`:** Magisk executes every executable file in `/data/adb/service.d/` at boot. Never leave `.bak` or `.disabled` copies inside `/data/adb/service.d/`; store backups in `/data/local/gabagool/backups/service.d/`.

## 4. Building from Source (Cross-Compilation)

Requires the ARM musl Buildroot toolchain (`arm-buildroot-linux-musleabihf-gcc`):

```sh
# 1. Player binary (rockbox.m6)
mkdir -p m6-arm-build && cd m6-arm-build
PATH="/path/to/toolchain/bin:$PATH" ../tools/configure --target=fiio_m6 --type=N
PATH="/path/to/toolchain/bin:$PATH" make -j$(nproc)

# 2. Static sandbox launcher
arm-buildroot-linux-musleabihf-gcc -O2 -Wall -Wextra -Werror -static \
    -o m6-gaba-launch utils/m6-hosted/m6_gaba_launch.c

# 3. Static Wi-Fi control helper
arm-buildroot-linux-musleabihf-gcc -O2 -Wall -Wextra -Werror -static \
    -o m6-wpa-ctrl-scan utils/m6-native/m6-wpa-ctrl-scan.c
```

For optional local Bluetooth A2DP backend compilation (BlueKitchen BTstack, excluded from GPLv2+ releases due to BSD-3 clause 4), see `NOTICE.md` and `docs/m6/BLUETOOTH_LICENCE.md`.

## 5. Packaging & Release Gate

- **Candidate archive (testing only, never claims stability):**
  ```sh
  bash utils/m6-native/make-candidate.sh \
      --player /path/to/rockbox.m6 \
      --version v1.5.1-m6-candidate \
      --out dist
  ```
- **Stable release archive (requires clean git tree, non-prerelease tag, fresh binary, and explicit verified gate):**
  ```sh
  M6_STABLE_GATE=verified bash utils/m6-native/make-release.sh \
      --player /path/to/rockbox.m6 \
      --version v1.5.1-m6 \
      --out dist
  ```

## 6. Uninstalling & Returning to Stock FiiO Firmware

### Disable GabagoolOS (keep files on `/data`)

```sh
adb shell 'su -c "touch /data/local/gabagool/disable-autostart && reboot"'
```

The FiiO M6 boots straight into stock FiiO Android/Music.

### Complete Uninstall

```sh
adb shell 'su -c "
rm -f /data/adb/service.d/*gabagool* /data/adb/service.d/*m6-wifi*
rm -rf /data/local/gabagool /data/m6-candidate-data /data/m6-session-log
reboot
"'
```

(Optionally remove `/data/local/br` if you also no longer want the Buildroot chroot and SSH server.) Your SD card music library (`/Music`) and stock FiiO firmware remain completely untouched.

For boot failures, black screen, or broken launcher recovery, see [`docs/m6/RECOVERY.md`](RECOVERY.md).
