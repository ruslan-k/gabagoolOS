# M6 known issues and limits

Statuses are `VERIFIED`, `FAILED`, `BLOCKED`, `NOT_TESTED`, `UNSUPPORTED`. Absence of a test is not an unsupported hardware feature.

## P0

- `FAILED` **Installed old code: power off leaves a running dark player at ~100% of one CPU core.** On boot `bd67f010-4a1d-4811-a45d-2e9340135a83`, player PID 27823 remained 4+ hours after `power: off, the card let go` and `M6_DISPLAY_CLOSED`. It is capless and runs as PID 1 in a private namespace; `system-fiio-m6.c:power_off()` calls `system("poweroff")` and unconditionally spins afterward. The candidate root handoff presented a software first frame on M6, then was automatically rolled back (exact old hashes verified); actual power request, SD cleanup, and cold start remain untested. Failure reason at syscall/PMIC level is inferred; an actual syscall trace was not taken.
- `NOT_TESTED` Early shutdown before the 180/210-second acceptance guards could race marker removal and select Android rescue or trigger a reboot. A safe design must account for this; no boot partition changes are permitted.
- `NOT_TESTED` FAT32 remains mounted after the stuck player exits its screen; clean unmount and persistent settings/metadata must be checked before physical shutdown.

## P1

- `FAILED` PCM START error branch sets `started=true` even when ioctl START fails (`pcm-m6.c`); confirmed by source, not yet fault-injected on the actual device. A minimal stop path must be tested in isolation and on hardware.
- `NOT_TESTED` Full sample-rate switching, gapless, USB mode, Bluetooth pairing/A2DP, saved Wi-Fi reconnect, line-out, battery critical path, large library memory usage and all static/dynamic menu actions. Some unsaved experiments in other worktrees should not be treated as fixes.
- `NOT_TESTED` UI latency percentiles, frame-time distribution, healthy idle CPU, current/energy, PSS slope and 24-hour uninterrupted audio. A prior runtime log showed >100 ms handlers and a 1002 ms stall, but no complete before/after distribution.

## Hardware / access constraints

- `VERIFIED` ADB shell cannot execute `/system/bin/sh` in native Linux (`Permission denied`); use pinned SSH through USB ADB forward for read-only observations. This is not evidence that the ADB transport is broken.
- `VERIFIED` Stock Linux kernel 3.18, ARM32 musl player in a capless PID/mount sandbox; it cannot directly issue a privileged global shutdown. A narrowly checked root supervisor request is required. This is a design constraint, not a reason to expose raw devices or grant `CAP_SYS_BOOT`.
- `NOT_TESTED` Unsupported features must be based on a concrete kernel/device probe before any UI item is classified `UNSUPPORTED`.
