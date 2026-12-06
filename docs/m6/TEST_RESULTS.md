# M6 test results

## 2026-12-06 baseline (native prepared unit)

- `VERIFIED` read-only identity: USB serial `0000048df47627d4`, kernel `3.18.14-user-g70eb6b8-dirty`, native Linux and BusyBox PID 1; ADB transport works but `/system/bin/sh` is denied; SSH through verified USB forward tcp:32222→tcp:2222 works. Boot ID `bd67f010-4a1d-4811-a45d-2e9340135a83`, uptime >35,858 s at collection. No raw partition writes.
- `VERIFIED` installed player SHA-256 `cb0bb3c94d30909f83fa16fe89f19452382c8738c6b68915a9a5e96aa878e231`; root supervisor SHA-256 `06ed6338a2666d0be8eb815f4f664d710e467273ec4856b8a8d80e74ecbb1c1e`; launcher SHA-256 `e661581dd15cdae60ef015b47c32fb9f2fb4740ae5fbe5e60f7709719ee1af62`. These are device-installed preimages, not newly built candidates.
- `FAILED` requested shutdown: `sloppy.log` last line `power: off, the card let go`; launcher last line `M6_DISPLAY_CLOSED frames=1394 retired=1394 failed=0`; PID 27823 remained running ~4 h afterward, panel dark (`bl_power=4`), PCM `SETUP`, CPU 99.8% of one core over 12.15s. See [performance](PERFORMANCE.md) and [known issues](KNOWN_ISSUES.md).
- `VERIFIED` security boundary: PID 27823 UID 0, GID 1023, CapEff/CapBnd 0, PID namespace differs from global PID 1. The supervisor and launcher are root-owned; the SD is a vfat RW mount `/run/m6-sd` owned uid/gid 1023.
- `NOT_TESTED` today: fresh physical playback, shutdown/reboot after patch, cold start, Wi-Fi, BT, UI p50/p95/p99, current draw, leak stress and 24-hour playback. Previous owner-confirmed headphone MP3 playback (2026-12-05) is historical evidence only; it does not certify all formats/routes.

## 2026-12-06 P0 shutdown candidate (host only; hardware NOT_TESTED)

- Minimal M6-only code: `system-fiio-m6.c` exits 80/81 instead of invoking BusyBox power applets in the capless namespace; existing launcher propagates the exit code; root `m6-gabagool.sh` records a latch, syncs, checks ordinary SD unmount, preserves same-boot ready markers for the boot guards, and asks the global init to shut down/reboot. On cleanup/backend error it sleeps instead of re-entering BusyBox `::respawn`. No change to launcher, p28, kernel, bootloader, or user data.
- `VERIFIED` six host tests of the **actual shell branch** using mocked `sync`, `umount`, `poweroff`, `reboot` and `sleep`: success 80/81, nonrequests 0/1/127/137/139/255, failed unmount and failed backend; latch blocks a simulated respawn; matching M6 `_exit` codes. A post-review change preserves the current-boot ready markers (for the 180/210-second guards) and checks early launcher exit codes. `sh -n` and `git diff --check` passed. Tests mock the privileged backend, not the device PMIC.
- `VERIFIED` clean isolated ARM32 musl build from `port-active` in `m6-arm-active` (not the dirty `port-pinned` tree); ELF 32-bit ARM EABI5 PIE; candidate SHA-256 `4d190872cf6eae5976a9d559974b6d32c42fb6ae49f72b0c70ae2864d1ccaa1f`, 11,418,824 bytes. Full build log: host-local `~/.hermes/cache/scratch/m6-build-active.log`; 141 warnings across the whole existing tree; compare warnings before calling any of them newly introduced. Device install/physical shutdown **not yet performed**.
- Regression: M6 BT snapshot parser and generic BT/tick-stall tests passed in a pre-existing Ubuntu 22.04 container with working ASan/UBSan runtimes. Library test fails to compile (`strlcpy` undeclared in its fixture); tagcache USB fixture links with undefined `__threads` on this host; EQ test requires unavailable old revision `6e7387fb29`. These are test-harness limitations, not physical successes.

## Consultation

- chatgpt-use reviewed remote commit `e4e41756` and suggested addressing PCM START failure. Independent follow-up on real shutdown evidence identified the more urgent privilege-namespace handoff bug; it recommended exact exit codes through the existing launcher, root-only shutdown, checked SD unmount, and no change to kernel/p28. Its review did not test the physical unit. See [progress](PROGRESS.md).
