# Installing native GabagoolOS on a prepared FiiO M6

**Read before touching the device:** this is a **single-device, prepared-root procedure**, not an installer for a stock M6. The two ZIPs change **only p28**. The internal p43 Linux filesystem, launcher, tested player, rescue access and SD content must already be present. If any preflight item fails, **stop**; installing the selector alone will not create Linux. Keep the existing Android recovery path. Do not flash p3/bootloader, kernel/DTB, `/system`, a full vendor OTA, or select **Wipe**.

The actual tested deployment wrote p28 with an immediate pre/post readback and an automatic V3 restore on mismatch. The **candidate ZIP is signed and byte-verified, but applying that candidate via the physical recovery menu was not tested**. Its presence here is not a claim of a general recovery-flash install. The rollback ZIP was checked against the SD copy, and the fail-closed return to Android was exercised.

## 1. Download, verify, and keep the rollback

Use the M6 files in this fork, **not** the HiBy R1 release linked elsewhere in the project:

- [Signed p28 selector candidate](recovery/M6-P28-GABAGOOL-DEFAULT.zip)
- [Signed p28 rollback](recovery/M6-P28-ROLLBACK-20261205.zip)
- [Checksums](recovery/SHA256SUMS)

Download both ZIPs and `SHA256SUMS` into the same local directory; from there run `sha256sum -c SHA256SUMS`. Both lines must say `OK`. Copy the **unchanged rollback ZIP** to the root of the M6's SD card **before** modifying p28. Do not format the card or remove its music/settings. Keep a second host-side copy. Recovery has no ADB shell: if you lose normal boot, the SD copy is your physical way back.

## 2. Preflight on the already-prepared M6

Charge the device and connect USB. With Android rescue booted and root access working, set your own `SERIAL` from `adb devices` (do not run these against an unspecified device). Confirm that no mode is armed, the internal root exists, the previously tested player/launcher/scripts are there, and the current p28 is the tested **V3** preimage. Only the unit that matches these checks is in scope.

```sh
adb devices
SERIAL='<your M6 ADB serial>'
adb -s "$SERIAL" shell 'su -c "R=/cache/compasos/root; test -f \$R/.m6-seed && test -f \$R/etc/m6-bootstrap-verified && test -x \$R/sbin/init && test -x \$R/usr/sbin/m6-gaba-launch && test -x \$R/etc/m6-gabagool.sh && test -x \$R/etc/m6-boot-guard.sh && test -f \$R/etc/inittab && test -x \$R/data/local/br/opt/gabagool/rockbox.m6 && test ! -e \$R/etc/m6-gabagool-default && test ! -e /cache/compasos/boot-once && echo PREPARED_ROOT_AND_FLAGS_OK"'
```

Compare the **actual root files** with the published snapshots before proceeding. On the tested unit their SHA-256 values were:

- `etc/m6-gabagool.sh`: `af654a423ba73211aa3c012bdf354f36660a11414ac8a565fcbce868c18f0627`
- `etc/m6-boot-guard.sh`: `49c1c625daf1c2a7f63f678829f241a6bba3d87c23050d5ff8306920c40b34bf`
- `etc/inittab`: `5bc048a6327c0348b10ac571ffd258cbf6b326ae084e7530fb0b75483bf8d7f8`
- `usr/sbin/m6-gaba-launch`: `2006e2f5adfd6828dd9d4cb4cacc4bb9837fffa167f53e6f85686cf3e2951883`
- `data/local/br/opt/gabagool/rockbox.m6`: `f3c76b260663b5e6f52ef06fee4f5789cd1d3c409d60ab97222af60a51a471d5`

The tested p28 V3 preimage is a **5,242,880-byte** image with SHA-256 `8843bf40fcbe98b6a6b127ad2b93e6d42e30b5faa9b1a8bc21bc7a9259a25a14`. Read it back and retain that image on your computer before any write. If any file, size, hash or marker differs, **stop** instead of assuming this candidate is safe for your device. The SD currently must contain both `Music/Floor1.mp3` and `.gabagoolos-m6`, because the startup gate checks those exact paths. This is a known validation shortcut, not a general library check.

## 3. Selector, bounded test, then permanent mode

Use the **tested ADB route** on the exact matched prepared unit: extract the target image from the signed candidate ZIP, back up the current p28, then write and read back exactly 5 MiB. Run this in a shell on your computer from the repository root; `SERIAL` must still point to the single confirmed M6. The restore function is intentionally staged *before* the write. **Never reboot after an error**; if even the restore fails, use the verified SD rollback in recovery.

```sh
set -e
P=utils/m6-native/recovery
DIR="$HOME/m6-p28-backup"
DEV=/dev/block/platform/13540000.dwmmc0/by-name/ramdisk
test ! -e "$DIR/p28-before.img" || { echo 'Backup exists; stop'; exit 1; }
mkdir -p "$DIR"
unzip -p "$P/M6-P28-GABAGOOL-DEFAULT.zip" p28-preimage.img > "$DIR/p28-candidate.img"
printf '%s  %s\n' 26e86083479201649ef65090d5ea5c9019a4b14a4778f6c7c25e70d05cd5aa8f "$DIR/p28-candidate.img" | sha256sum -c -
adb -s "$SERIAL" shell "su -c 'set -e; dd if=$DEV of=/data/local/tmp/m6-p28-before.img bs=4096 count=1280 2>/dev/null; chmod 0644 /data/local/tmp/m6-p28-before.img'"
adb -s "$SERIAL" pull /data/local/tmp/m6-p28-before.img "$DIR/p28-before.img"
printf '%s  %s\n' 8843bf40fcbe98b6a6b127ad2b93e6d42e30b5faa9b1a8bc21bc7a9259a25a14 "$DIR/p28-before.img" | sha256sum -c -
adb -s "$SERIAL" push "$DIR/p28-before.img" /data/local/tmp/m6-p28-old.img
adb -s "$SERIAL" push "$DIR/p28-candidate.img" /data/local/tmp/m6-p28-new.img
restore_v3() {
  echo 'Restoring saved V3 preimage — do not reboot until verified'
  adb -s "$SERIAL" shell "su -c 'set -e; dd if=/data/local/tmp/m6-p28-old.img of=$DEV bs=4096 count=1280 2>/dev/null; sync; dd if=$DEV of=/data/local/tmp/m6-p28-restored.img bs=4096 count=1280 2>/dev/null; cmp /data/local/tmp/m6-p28-old.img /data/local/tmp/m6-p28-restored.img; chmod 0644 /data/local/tmp/m6-p28-restored.img'"
  adb -s "$SERIAL" pull /data/local/tmp/m6-p28-restored.img "$DIR/p28-restored.img"
  cmp "$DIR/p28-before.img" "$DIR/p28-restored.img"
}
if ! adb -s "$SERIAL" shell "su -c 'set -e; dd if=/data/local/tmp/m6-p28-new.img of=$DEV bs=4096 count=1280 2>/dev/null; sync; dd if=$DEV of=/data/local/tmp/m6-p28-after.img bs=4096 count=1280 2>/dev/null; cmp /data/local/tmp/m6-p28-new.img /data/local/tmp/m6-p28-after.img; chmod 0644 /data/local/tmp/m6-p28-after.img'"; then
  restore_v3; exit 1
fi
if ! adb -s "$SERIAL" pull /data/local/tmp/m6-p28-after.img "$DIR/p28-after.img" || ! cmp "$DIR/p28-candidate.img" "$DIR/p28-after.img"; then
  restore_v3; exit 1
fi
printf '%s  %s\n' 26e86083479201649ef65090d5ea5c9019a4b14a4778f6c7c25e70d05cd5aa8f "$DIR/p28-after.img" | sha256sum -c -
echo 'New p28 independently verified; safe to run the no-mode reboot test'
```

The candidate ZIP is retained as a signed artifact, but **physical-recovery installation of that candidate was not tested**. Unlike the ADB route above, recovery offers no ADB shell to perform the immediate pre-reboot readback. The rollback ZIP remains the known physical recovery path.

With **neither** mode marker set, reboot once and confirm the new selector still loads Android rescue. Then test its *one-shot* Linux route; the selector consumes the flag before entering Linux:

```sh
adb -s "$SERIAL" shell 'su -c "set -e; test ! -e /cache/compasos/root/etc/m6-gabagool-default; test ! -e /cache/compasos/boot-once; printf \"M6_LINUX_ONCE_V1\\n\" > /cache/compasos/boot-once.new; chown 0:0 /cache/compasos/boot-once.new; chmod 0600 /cache/compasos/boot-once.new; sync; mv /cache/compasos/boot-once.new /cache/compasos/boot-once; sync"'
adb -s "$SERIAL" reboot
```

Confirm BusyBox PID 1, visible GabagoolOS, a real headphone track, and automatic Android return after about 180 seconds with the one-shot flag absent. If a step fails, first identify whether the selector handed off and the gate held: a missing committed triple is **not** a reason to restore p28. Do not enable the persistent marker. Restore p28 only after an independently verified p28 defect and separate authorization; the recovery ZIP is the last-resort physical fallback, not a response to a gate hold.

**Preflight on this revision:** the selector checks `boot-once` *twice*. Exact content alone passes the first read, but the second requires root-owned mode `0600`; `0644` falls back to Android without consuming the flag or appending a persistent selector log. Read back the final flag mode before reboot. A Linux boot may still fail closed if `/data/m6-deploy/prod` lacks a committed triple; that is not a selector failure and must not be bypassed with a fake session. See [current progress](../../docs/m6/PROGRESS.md).

**NO-GO in the present configuration:** the gate has no persistent committed triple and the one-shot did not launch a player. Do not run the following historical default-marker commands until a trusted triple, real playback and rollback are verified. After those gates pass, while in Android rescue with no one-shot flag, the marker can be enabled atomically. These commands affect **only the selector's file inside the prepared internal root**, not p3 or user SD content:

```sh
adb -s "$SERIAL" shell 'su -c "set -e; R=/cache/compasos/root; test ! -e /cache/compasos/boot-once; test ! -e \$R/etc/m6-gabagool-default; printf \"M6_GABAGOOL_DEFAULT_V1\\n\" > \$R/etc/m6-gabagool-default.new; chown 0:0 \$R/etc/m6-gabagool-default.new; chmod 0600 \$R/etc/m6-gabagool-default.new; sync; mv \$R/etc/m6-gabagool-default.new \$R/etc/m6-gabagool-default; sync; stat -c \"%a %u %g %s\" \$R/etc/m6-gabagool-default; cat \$R/etc/m6-gabagool-default"'
adb -s "$SERIAL" reboot
```

Expected file: root:root, `0600`, content exactly `M6_GABAGOOL_DEFAULT_V1` plus newline (23 bytes). **Do not reboot if it differs.** After the reboot check a *new* boot ID, BusyBox PID 1, the player on screen, `AudioMixer CH1 Mixer En = On`, and a real track heard through headphones. Check again **after 210 seconds**: the same boot ID must remain, the selector log must contain `M6_SELECTOR_DEFAULT_ACCEPTED`, and the player must still be alive. Repeat a reboot and the >210-second check. These tests were observed on this unit; a full power-off cold start and long-term uptime are not yet proven.

## Recovery / undo

If native Linux and its rescue shell are responsive, remove `/etc/m6-gabagool-default` from the **internal root** and reboot; a missing marker chooses Android rescue. If it is not responsive, power off with a long Power hold. Enter the physical recovery menu using **Vol− + Power**, select **Apply update from SD card**, select the unchanged `M6-P28-ROLLBACK-20261205.zip`, then **Reboot system now**. **Never select a full OTA or Wipe.** This rollback changes p28 only; p43 and the SD are left intact. After boot, verify Android rescue and the p28 readback rather than assuming the menu action worked. If a default marker was left in p43, it is inert under the rollback p28 but will become active again if the candidate p28 is reinstalled.

For the architecture, source, artifact hashes and known SD dependency, see [the M6 port README](README.md).
