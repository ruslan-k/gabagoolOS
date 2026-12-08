# Recovery on the FiiO M6

Two independent paths exist. Use the first one that matches the symptom.

## 1. The unit boots Linux but you want Android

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
