# Recovery on the FiiO M6

Choose the path that matches how your FiiO M6 boots.

## 0. Hosted install (current default under stock Android + `/data/local/br`)

GabagoolOS for FiiO M6 runs in userspace on `/data/local/` and never modifies the
kernel, bootloader, DTB, recovery, `p28`, or `/system`.

- **Return to stock FiiO Android immediately:** create the disable flag and reboot:
  ```sh
  # Over ADB:
  adb shell 'su -c "touch /data/local/gabagool/disabled && reboot"'
  # Or over Wi-Fi SSH (port 2222):
  ssh -p 2222 root@<m6-ip> 'touch /data/local/gabagool/disabled && reboot'
  ```
- **Automatic boot recovery:** `hosted-autostart.sh` checks for `M6_PRESENT frames=1`
  during startup. If the player fails to come up, it automatically disables autostart
  and restarts Android `surfaceflinger`.
- **Rollback or recover from an interrupted hosted install/update:**
  ```sh
  sh utils/m6-hosted/m6-hosted-install.sh --serial <adb-serial> --mode rollback --apply
  sh utils/m6-hosted/m6-hosted-install.sh --serial <adb-serial> --mode recover --apply
  ```
- **Restore a previous player binary manually:** stop `m6-gaba-launch` first (to avoid
  `SIGBUS`), copy a backup from `/data/local/gabagool/backups/tx-*/` or
  `/data/local/br/opt/gabagool/rockbox.m6.bak-*` to `rockbox.m6.new`, set
  `chown 0:0 && chmod 0755`, `sync`, `mv -f rockbox.m6.new rockbox.m6`, and confirm
  `sha256sum`.

## 1. Legacy native Linux boot (`p28` / `/cache/compasos/root`)

Normal boot chooses the default marker at `/etc/m6-gabagool-default` inside
the internal root (`/cache/compasos/root`). With that file removed, the
selector falls back to Android rescue. Native Linux runs `m6-dropbear`; use
it, not `adb shell` (Android's `/system/bin/sh` is on the `noexec` p42):

```sh
adb -s <serial> forward tcp:32222 tcp:2222
ssh -p 32222 root@127.0.0.1 'rm -f /cache/compasos/root/etc/m6-gabagool-default; sync'
adb -s <serial> reboot
```

## 2. The unit does not boot at all

Physical recovery menu: **Vol- + Power**, then **Apply update from SD card**,
then select the unchanged `M6-P28-ROLLBACK-20261205.zip`, then **Reboot system
now**. Never select a full OTA and never select **Wipe**: both destroy data
and are not part of this port.

The rollback changes p28 only. p43 and the SD card are left intact. After
booting, verify Android rescue and read p28 back instead of assuming the menu
action worked; the full procedure with hashes is in
[INSTALL.md § Recovery / undo](../../utils/m6-native/INSTALL.md).

## 3. The player exits instead of running

Check, in this order: the launcher requires a FAT32 card mounted at
`/data/mnt/sd_0`; the card must contain the gate markers the current build
expects (`.gabagoolos-m6`); the session log `/data/m6-candidate-session.log`
records the verdict and the artifact hash of every run. A failed candidate
never replaces production, so the player is still there.

## What not to do

- Do not flash p3, the bootloader, the kernel or the DTB to "fix" a player
  problem. None of the documented failures need it.
- Do not fake a session lock, an `ACCEPTED` verdict or a gate marker to get
  past the production gate.
- Do not delete the rollback zip from the card.
