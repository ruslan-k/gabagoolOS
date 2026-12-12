# Installing, Updating, and Uninstalling GabagoolOS on FiiO M6

> **Important:** GabagoolOS for FiiO M6 runs in userspace under `/data/local/` inside an isolated sandbox (`m6-gaba-launch`). It **never** flashes or modifies the FiiO M6 kernel, bootloader, DTB, recovery, `p28`, or `/system` firmware partitions. **Never use HiBy R1 `.upt` packages on a FiiO M6.**

## Supported Scenarios & Storage Requirements

Do not conflate `/cache` (used only by the legacy native boot layout) with `/data` (used by the hosted layout):

| Scenario | Target State | Tool | Destination Filesystem | Required Free Space | Verification Status |
|---|---|---|---|---|---|
| **A. Update prepared hosted M6** | Rooted M6 with existing `/data/local/br` | `m6-hosted-install.sh --mode update` (full bundle) or `m6-update.sh` (single binary) | `/data` only (`/cache` = 0 KiB) | Bundle unpacked + uncompressed `.tar` staging + backup + 16 MiB headroom (~150 MiB on `/data`, where prepared M6 has ~635 MiB free); single binary ~30 MiB | **DEVICE_VERIFIED** via real USB ADB (`0000048df47627d4`: `status`, dry-run, `update --apply`, `rollback --apply`, re-`update --apply` after `ROLLED_BACK`, `m6-update.sh` dry-run) + host fake-ADB |
| **B. Clean install on rooted stock M6** | Stock Android 7.0 (`1.0.4`) + Magisk root (`/data/adb`), no prior `/data/local/br` | `m6-hosted-install.sh --mode install` | `/data` only (`/cache` = 0 KiB) | Minimal musl runtime + player + 42 codecs + helpers (~19 MiB unpacked) + uncompressed staging tar (~19 MiB) + 16 MiB headroom (~55 MiB on `/data`, where stock `/data` has ~624 MiB free) | Automated fake-ADB & fault-injection tested; clean-stock hardware test requires a second/clean rooted M6 (never wipe the sole working unit without explicit permission) |
| **C. Unrooted stock M6 onboarding** | Unmodified stock FiiO M6 without root | Not automated (`M6-I1`) | N/A | Requires user-applied Magisk root first; stock `/cache` (~29 MiB free) cannot hold legacy `/cache/compasos/root` | `BLOCKED_EXTERNAL` |

---

## Scenario A — Updating an Existing Prepared Hosted M6

### Option A1: Full hosted bundle update (`m6-hosted-install.sh`, recommended)

Dry-run first (read-only; verifies ADB serial, model `FiiO M6`, board `smdk7270`, firmware `1.0.4`, root, battery >= 25% or charging, bundle `SHA256SUMS` + `PROVENANCE.json`, absence of prohibited BTstack binaries, `/data` free space, and absence of an interrupted transaction):

```sh
sh utils/m6-hosted/m6-hosted-install.sh \
    --serial <adb-serial> \
    --mode update \
    --bundle /path/to/v1.5.1-m6-candidate.tar.gz
```

Apply the update (stops running player/broker cleanly, backs up managed targets to `/data/local/gabagool/backups/tx-<ts>/`, preserves user Dropbear keys and optional local `m6-bt-a2dp`, atomically swaps binaries, verifies read-back hashes, runs `m6-gaba-launch --self-test`, and starts the player verifying `M6_PRESENT frames=1`; rolls back automatically on any check failure):

```sh
sh utils/m6-hosted/m6-hosted-install.sh \
    --serial <adb-serial> \
    --mode update \
    --bundle /path/to/v1.5.1-m6-candidate.tar.gz \
    --apply
```

Add `--with-ssh` to also update `busybox`/`dropbear` and `/data/adb/service.d/40-m6-sshd.sh` (only when the bundle was built with `--ssh-target`). Add `--no-start` to skip launching the player after self-test.

### Option A2: Single player binary update (`m6-update.sh`)

`utils/m6-native/m6-update.sh` updates **one** target file inside an existing root directory. It is dry-run by default and requires explicit `--serial`, `--player`, `--sha256`, `--root`, and `--target`:

```sh
SHA=$(sha256sum /path/to/rockbox.m6 | awk '{print $1}')

# Dry-run (read-only)
sh utils/m6-native/m6-update.sh \
    --serial <adb-serial> \
    --player /path/to/rockbox.m6 \
    --sha256 "$SHA" \
    --root /data/local/br \
    --target opt/gabagool/rockbox.m6

# Apply
sh utils/m6-native/m6-update.sh \
    --serial <adb-serial> \
    --player /path/to/rockbox.m6 \
    --sha256 "$SHA" \
    --root /data/local/br \
    --target opt/gabagool/rockbox.m6 \
    --apply
```

What `m6-update.sh` actually verifies and does:
1. Validates `--serial`, `ro.product.model=FiiO M6`, `ro.product.device=smdk7270`, root `su`, target path containment under `--root`, local SHA-256 match, free space on target parent filesystem, and battery >= 25% (or charging).
2. Pushes to `/data/local/tmp`, checks SHA-1, backs up the existing target to `<target>.bak-<ts>-<pid>` with SHA-1 verification, stages `.new` (`chmod 0755`), `sync`, atomic `mv`, and verifies read-back SHA-1 (restoring `.bak` automatically only if read-back is corrupted).
3. **Important:** `m6-update.sh` does **not** run a candidate soak, does **not** verify `M6_PRESENT frames=1`, and does **not** perform runtime rollback on player crash. Stop the running player cleanly before updating and verify startup separately via `m6-gaba-launch` or `hosted-autostart.sh` (or use Option A1 `m6-hosted-install.sh --mode update`).

---

## Scenario B — Clean Installation on a Rooted Stock FiiO M6

Prerequisites:
- FiiO M6 on stock firmware `1.0.4` (`smdk7270`) with Magisk root (`su` and `/data/adb` present) and USB ADB enabled.
- A self-contained hosted bundle archive built via `utils/m6-hosted/build-hosted-bundle.sh` (includes minimal musl `/lib`, `rockbox.m6`, all 42 `.codec` files, static `m6-gaba-launch`, `m6-wpa-ctrl-scan`, `m6-seccomp-wrap`, hosted scripts, and Magisk hooks — no pre-existing `/data/local/br` or private build paths needed).

```sh
# 1. Dry-run preflight & storage check on /data
sh utils/m6-hosted/m6-hosted-install.sh \
    --serial <adb-serial> \
    --mode install \
    --bundle /path/to/v1.5.1-m6-candidate.tar.gz

# 2. Apply clean install (add --with-ssh if bundle includes busybox/dropbear)
sh utils/m6-hosted/m6-hosted-install.sh \
    --serial <adb-serial> \
    --mode install \
    --bundle /path/to/v1.5.1-m6-candidate.tar.gz \
    --apply
```

### Hosted Runtime Component Layout

| Component | Device Path | Owner / Mode | Purpose |
|---|---|---|---|
| Player binary | `/data/local/br/opt/gabagool/rockbox.m6` | `0:0` `0755` | GabagoolOS 1.5 Rockbox/LVGL player |
| Audio codecs (42) | `/data/local/br/opt/gabagool/codecs/*.codec` | `0:0` `0644` | MP3, FLAC, WAV, AAC, Vorbis, Opus, ALAC, etc. |
| Musl runtime | `/data/local/br/lib/{libc.so,ld-musl-armhf.so.1,...}` | `0:0` `0755` | Minimal musl dynamic loader (~684 KiB) |
| Sandbox launcher | `/data/local/br/m6-gaba-launch` | `0:0` `0755` | Mount/PID/UTS namespaces, `NO_NEW_PRIVS`, Linux 3.18 seccomp `ENOSYS` filter |
| Wi-Fi ctrl helper | `/data/local/br/usr/sbin/m6-wpa-ctrl-scan` | `0:0` `0755` | `stdin`-based `wpa_supplicant` client (no PSK in `argv`) |
| Seccomp wrapper | `/data/local/br/usr/sbin/m6-seccomp-wrap` | `0:0` `0755` | Eliminates 115 ms Linux 3.18 `compat_ni_syscall` stalls for musl helpers/SSH |
| Hosted autostart | `/data/local/gabagool/autostart.sh` | `0:0` `0755` | Starts player on boot, confirms `M6_PRESENT frames=1`, falls back to Android on failure |
| Player starter | `/data/local/gabagool/start-player.sh` | `0:0` `0755` | Stops bootanim flicker and runs `m6-gaba-launch --keep-card` |
| Wi-Fi broker | `/data/local/gabagool/m6-wifi-broker.sh` | `0:0` `0755` | Single-instance host IPC broker (`/data/local/gabagool/wifi-ipc/`) |
| Wi-Fi SELinux hook | `/data/adb/post-fs-data.d/50-m6-wpa-reply.sh` | `0:0` `0755` | Narrow `allow wpa magisk unix_dgram_socket { sendto }` (`Enforcing` preserved) |
| Cold-boot fallback hook | `/data/adb/post-fs-data.d/90-gabagool-boot.sh` | `0:0` `0755` | Detached `setsid` fallback launcher for `autostart.sh` (and SSH if installed) when Magisk v20.4 FDE `late_start` races ahead of `post-fs-data` and skips `service.d` |
| Cold-boot hook | `/data/adb/service.d/90-gabagool.sh` | `0:0` `0755` | Calls `/data/local/gabagool/autostart.sh` at boot (deduplicated via atomic per-boot lock) |
| SSH boot hook *(optional)* | `/data/adb/service.d/40-m6-sshd.sh` | `0:0` `0755` | Starts key-only Dropbear on port 2222 inside `/data/local/br` |
| Bluetooth backend *(local only)* | `/data/local/br/usr/data/m6-bt-a2dp` | `0:0` `0755` | Optional locally compiled BTstack A2DP source (**excluded** from GPLv2+ bundles) |

> **Note on `/data/adb/service.d/`:** Magisk executes every executable file in `/data/adb/service.d/` at boot. Never leave `.bak` or `.disabled` copies inside `/data/adb/service.d/`; `m6-hosted-install.sh` stores all backups under `/data/local/gabagool/backups/tx-<ts>/`.

---

## Scenario C — Legacy Native `/cache` Preflight & Unrooted Onboarding

- `utils/m6-native/m6-install-preflight.sh --device <adb-serial> [--updating]` checks the **legacy native `/cache/compasos/root` + `p28` rollback zip layout** (not the hosted `/data/local/br` layout). On a stock `/cache` partition (~29 MiB free), it fails closed as designed.
- Unrooted stock FiiO M6 onboarding has no safe automated flow without rooting/unlocking the stock Android 7.0 firmware (`M6-I1`, `BLOCKED_EXTERNAL`).

---

## Building & Freezing a Self-Contained Hosted Bundle from Source

Requires the ARM musl Buildroot toolchain (`arm-buildroot-linux-musleabihf-gcc`):

```sh
# 1. Build player binary + 42 codecs
mkdir -p m6-arm-build && cd m6-arm-build
PATH="/path/to/toolchain/bin:$PATH" ../tools/configure --target=fiio_m6 --type=N
PATH="/path/to/toolchain/bin:$PATH" make -j$(nproc)
cd ..

# 2. Freeze an immutable hosted bundle with build-time PROVENANCE.json + SHA256SUMS
sh utils/m6-hosted/build-hosted-bundle.sh \
    --version v1.5.1-m6-candidate \
    --player m6-arm-build/rockbox.m6 \
    --codecs-dir m6-arm-build/lib/rbcodec/codecs \
    --cc /path/to/toolchain/bin/arm-buildroot-linux-musleabihf-gcc \
    --build-dir m6-arm-build \
    --out dist/hosted
```

Add `--ssh-target /path/to/buildroot/output/target` to include GPLv2 `busybox` and MIT `dropbear` in the bundle. For optional local Bluetooth A2DP backend compilation (BlueKitchen BTstack, excluded from GPLv2+ bundles due to BSD-3 clause 4), see `NOTICE.md` and `docs/m6/BLUETOOTH_LICENCE.md`.

### Packaging Single-Binary Archives with Build Provenance

Keep single-binary outputs in a separate directory (`dist/binary`) from hosted bundles (`dist/hosted`):

```sh
# Candidate archive (never claims stability)
sh utils/m6-native/make-candidate.sh \
    --player m6-arm-build/rockbox.m6 \
    --provenance dist/hosted/v1.5.1-m6-candidate/PROVENANCE.json \
    --version v1.5.1-m6-candidate \
    --out dist/binary

# Stable release archive (only after all hardware, installer, and recovery gates pass)
M6_STABLE_GATE=verified sh utils/m6-native/make-release.sh \
    --player m6-arm-build/rockbox.m6 \
    --provenance dist/hosted/v1.5.1-m6/PROVENANCE.json \
    --version v1.5.1-m6 \
    --out dist/binary
```

---

## Rollback, Interrupted-Install Recovery & Uninstalling

```sh
# Check live installation & transaction state (read-only)
sh utils/m6-hosted/m6-hosted-install.sh --serial <adb-serial> --mode status

# Roll back last install/update transaction (verifies restored checksums)
sh utils/m6-hosted/m6-hosted-install.sh --serial <adb-serial> --mode rollback --apply

# Recover from an interrupted install (clears lock/staging, restores backup, sets disabled)
sh utils/m6-hosted/m6-hosted-install.sh --serial <adb-serial> --mode recover --apply

# Disable GabagoolOS without deleting files (boots straight to stock FiiO Android)
adb -s <adb-serial> shell 'su -c "touch /data/local/gabagool/disabled && reboot"'

# Uninstall hooks and /data/local/gabagool (add --purge-rootfs to also remove /data/local/br
# once all mounts beneath /data/local/br are unmounted; note --purge-rootfs deletes Dropbear keys)
sh utils/m6-hosted/m6-hosted-install.sh --serial <adb-serial> --mode uninstall --apply
```

Your SD card music library (`/Music`) and stock FiiO firmware partitions are never modified. For boot failures or black screen recovery, see [`docs/m6/RECOVERY.md`](RECOVERY.md).
