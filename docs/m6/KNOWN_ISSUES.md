# M6 known issues and limits

Statuses are `VERIFIED`, `FAILED`, `BLOCKED`, `NOT_TESTED`, `UNSUPPORTED`. Absence of a test is not an unsupported hardware feature.

## P0

- `FAILED` **Installed old code: power off leaves a running dark player at ~100% of one CPU core.** On boot `bd67f010-4a1d-4811-a45d-2e9340135a83`, player PID 27823 remained 4+ hours after `power: off, the card let go` and `M6_DISPLAY_CLOSED`. It is capless and runs as PID 1 in a private namespace; `system-fiio-m6.c:power_off()` calls `system("poweroff")` and unconditionally spins afterward. The candidate root handoff presented a software first frame on M6, then was automatically rolled back (exact old hashes verified); actual power request, SD cleanup, and cold start remain untested. Failure reason at syscall/PMIC level is inferred; an actual syscall trace was not taken.
- `BLOCKED` Early power request before a first frame may fail to unmount the SD or fail in the power backend, then enter hold with no accepted ready marker; the p28 selector at 180 s and secondary guard at 210 s can still disable native default and reboot. Source analysis confirmed the gap; the installed old pair is unaffected by this not-yet-deployed handoff, but a future deployment needs a safe policy. No boot partition changes are permitted. Physical poweroff is also blocked until an independent way to turn the M6 on again is verified.
- `NOT_TESTED` Launcher timeout cleanup on the *real* long-lived M6 player. An isolated test-only PID-namespace init on M6 did verify that the candidate launcher signal/wait routines kill/reap a TERM-ignoring PID 1 and that parent SIGKILL triggers PDEATHSIG. It did not execute the player or install the new launcher/supervisor, so it is not production timeout validation. The currently installed launcher is still the old `e661581d...` version.
- `NOT_TESTED` FAT32 remains mounted after the stuck player exits its screen; clean unmount and persistent settings/metadata must be checked before physical shutdown.

## P1

- `FAILED` (root cause found, fix built, not yet flashed) **Player lives forever after
  its own cleanup.** Measured 2026-12-06 with the stuck PID 15393: main thread
  `libc.so` is `R`, 100 % of one core, ~2.3 ticks/ms (`schedstat` runtime delta
  305 s over 30 s wall); threads 15395/15397/15436 are idle in
  `do_sigtimedwait`/`futex`. The log ends with a clean `M6_DISPLAY_CLOSED` and
  `stream error state=3`, i.e. the end-of-playback path. `shutdown_hw()` in
  `firmware/powermgmt.c` then executed `sleep(HZ/4)` (`usleep`) in the main
  thread while the other threads were blocked; on this host that sleep never
  returns because `usleep` keeps the main thread runnable in a loop. Fix:
  under `FIIO_M6_LINUX` the function now calls `power_off()`/`system_reboot()`
  (which are `_exit(80)/(81)`) immediately, without `sleep()`. The earlier
  "23 s quantization" was sampling artefacts of separate SSH sessions, not a
  real period.
- `FAILED` (analysis complete) **Installed old player burns the CPU in bursts after a failed start.** Verified 2026-12-06 08:44–08:50 on boot `bd67f010…`, PID 15393 (`libc.so ./opt/gabagool/rockbox.m6`, state `R`, 4 threads):
  its own log ends with `M6 pcm: stream error state=3 … frames=333824` and `M6_DISPLAY_CLOSED frames=290`, yet the process stays in state `R` for hours. utime+stime is **frozen for 5–6 s at a time and then jumps by ~2,300 ticks (~23 s of CPU) in single samples**, producing a squashed-looking 50 % system load and ~218 % "average" for the player. Idle (pre-start) state was separately measured at **0 ticks / 10 s**.
  Interpretation: after the failed start a thread livelocks/computes for ~23 s. **Not yet attributed** — no perf/ftrace available, `gdb` absent, `strace` present but attaching must be a separate, reversible experiment.
  Impact: heat and battery drain, not a functional crash; the UI stays responsive.
  Cause is in the dark/screen-off path (`M6_DISPLAY_CLOSED`) together with the PCM error path (`pcm-m6.c` sets `started=true` even when the START ioctl fails — see the entry below). Both are P0-adjacent for power, not for data.
- `VERIFIED` System context of that run: `ksoftirqd` 0:31 CPU, `rcu_preempt` 15:22, `migration/0` 14:16, kernel `kworker/0:0` ~7.5 %, `m6-bt-service.sh` 2.5–8.5 % (1 s poll), adbd 1.2 %, dropbear 0.6 %. The player is the dominant consumer, the BT poll is second.
- `VERIFIED` `/` (mmcblk0p43) is **100 % full** (284.6 / 290.6 MB) and `/data` lives on it: any write that is not a same-size atomic replacement risks `ENOSPC` mid-write. A shadow deployment on `/data` failed with `cp: write error: No space left on device`. Drills must run on `/run` or the microSD until free space exists.
- `VERIFIED` `/` and `/system` are `noexec` for the microSD path and the player is not started from there; a deploy script on `/run/m6-sd` can only be run as `sh <file>`.

- `FAILED` PCM START error branch sets `started=true` even when ioctl START fails (`pcm-m6.c`); confirmed by source, not yet fault-injected on the actual device. A minimal stop path must be tested in isolation and on hardware.
- `NOT_TESTED` Full sample-rate switching, gapless, USB mode, Bluetooth pairing/A2DP, saved Wi-Fi reconnect, line-out, battery critical path, large library memory usage and all static/dynamic menu actions. Some unsaved experiments in other worktrees should not be treated as fixes.
- `NOT_TESTED` UI latency percentiles, frame-time distribution, healthy idle CPU, current/energy, PSS slope and 24-hour uninterrupted audio. A prior runtime log showed >100 ms handlers and a 1002 ms stall, but no complete before/after distribution.

## Hardware / access constraints

- `VERIFIED` ADB shell cannot execute `/system/bin/sh` in native Linux (`Permission denied`); use pinned SSH through USB ADB forward for read-only observations. This is not evidence that the ADB transport is broken.
- `VERIFIED` Stock Linux kernel 3.18, ARM32 musl player in a capless PID/mount sandbox; it cannot directly issue a privileged global shutdown. A narrowly checked root supervisor request is required. This is a design constraint, not a reason to expose raw devices or grant `CAP_SYS_BOOT`.
- `NOT_TESTED` Unsupported features must be based on a concrete kernel/device probe before any UI item is classified `UNSUPPORTED`.
