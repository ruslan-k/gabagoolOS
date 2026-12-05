# FiiO M6: native GabagoolOS on internal storage

This is the **device-tested M6 port in this fork**, not the HiBy R1 release. The stock M6 kernel starts a Linux/BusyBox PID 1 from the internal p43 ext4 root; GabagoolOS and its launcher also live there. Android does not run during normal playback. Music and player settings remain on the SD card.

**Not a standalone installer.** The signed candidate ZIP changes **only p28 (ramdisk)**. It does not create or populate the p43 root, copy the player/codecs, configure an SD card, replace the kernel or install a bootloader. Do not apply it to an M6 without the verified internal Linux root and a known-working recovery path. The signed p28 images include device firmware components; signing private keys and device-specific root contents are not published.

## Files

- [`m6-init-gabagool-default.c`](m6-init-gabagool-default.c): static ARM32 PID-1 selector; defaults to the existing Android rescue path unless a validated native mode is armed.
- [`inittab`](inittab), [`m6-gabagool.sh`](m6-gabagool.sh), [`m6-boot-guard.sh`](m6-boot-guard.sh): deployed internal-root startup and fail-closed guard.
- [`../m6-hosted/m6_gaba_launch.c`](../m6-hosted/m6_gaba_launch.c): shared cap-dropping player launcher, including the native `/run/m6-sd` bind. The player/codec and audio-route sources are in this repository's `firmware/` and `apps/` trees.
- [`recovery/M6-P28-GABAGOOL-DEFAULT.zip`](recovery/M6-P28-GABAGOOL-DEFAULT.zip): signed p28-only selector candidate for an **already prepared** M6.
- [`recovery/M6-P28-ROLLBACK-20261205.zip`](recovery/M6-P28-ROLLBACK-20261205.zip): signed p28-only rollback for the tested device. This does not erase the internal Linux root or SD contents.

Verify downloads with [`recovery/SHA256SUMS`](recovery/SHA256SUMS) (`sha256sum -c SHA256SUMS` from that directory). The ZIPs are binary artifacts of the tested device, not general-purpose stock firmware. Never choose a full vendor OTA or **Wipe** as a substitute for the p28 rollback.

## Boot and recovery contract

The selector requires a root-owned mode-0600 `m6-gabagool-default` file in the internal root's `/etc` containing exactly `M6_GABAGOOL_DEFAULT_V1` plus newline. On each boot, the native launcher mounts the SD, starts the capless player, and writes a *fresh boot-ID* ready marker only after its first presented frame. After 180 seconds the selector either records `DEFAULT_ACCEPTED`, or clears the default marker and reboots to the existing Android rescue environment. The separate 210-second guard must not fire first. A one-shot flag is available for bounded tests; it is consumed before handoff and always reboots at 180 seconds. Neither mode writes the bootloader (p3), kernel, DTB, `/system`, or user media.

For the tested unit the rollback ZIP is also kept at the **SD root**. If normal boot becomes unreachable: power off with a long Power hold, enter the device's recovery menu with **Vol− + Power**, choose **Apply update from SD card**, select exactly `M6-P28-ROLLBACK-20261205.zip`, then **Reboot system now**. Recovery has no ADB shell. Verify the restored p28/boot ID after it boots; do not assume selecting a ZIP was successful.

## Tested scope and limits

- The p28 image SHA-256 is `26e86083479201649ef65090d5ea5c9019a4b14a4778f6c7c25e70d05cd5aa8f`; the native player binary SHA-256 is `f3c76b260663b5e6f52ef06fee4f5789cd1d3c409d60ab97222af60a51a471d5`.
- No native-mode marker booted Android. A one-shot native boot returned at 180 seconds. Removing the current-boot ready marker in a default-mode test cleared the default (`DEFAULT_DISABLED`) and returned to Android. Two later default-mode reboots selected BusyBox PID 1, mounted p43 as `/`, accepted after 180 seconds, and remained in Linux past 210 seconds. The owner confirmed the physical UI and headphone music; CH1 mixer opens automatically in `audiohw-m6.c`.
- **SD required:** the current startup gate explicitly checks `/Music/Floor1.mp3` and `/.gabagoolos-m6` on the SD. Removing that particular test track or the SD makes the default-mode boot fail closed to Android. This is a single-device validation shortcut, not a general M6 installer.
- An unplugged power-off/cold start, long-duration uptime, broader libraries and SD-absent recovery were **not tested**. No claim is made that every GabagoolOS feature works on this port.

To build the selector source, use an ARM32 musl cross-compiler with `-O2 -static -marm -mcpu=cortex-a53 -mfloat-abi=hard -Wall -Wextra -Werror`. Building a *signed* p28 ZIP also requires the tested 5 MiB base ramdisk, stock recovery updater and matching signing credentials; those private inputs are not in this repository. The included ZIPs are the byte-verified install/rollback artifacts for this unit.
