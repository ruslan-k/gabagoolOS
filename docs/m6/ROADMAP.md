# FiiO M6 roadmap

Scope: `sync/1.2.9-m6`, native Linux 3.18 on the prepared M6, Rockbox/Sloppy. `DEVICE_VERIFIED` means observed on the physical unit; `HOST_VERIFIED` means a named host test passed. Neither is inferred from a successful build. See [functional matrix](FUNCTIONAL_MATRIX.md), [performance](PERFORMANCE.md), [test results](TEST_RESULTS.md), [known issues](KNOWN_ISSUES.md), and [progress](PROGRESS.md). No bootloader/kernel/DTB/p28/recovery changes are in scope.

## P0 — protect the unit and its media

- [x] Diagnose one-shot selector handoff without p28 writes: root-owned `0600` marker booted Linux and was consumed; watchdog returned to Android. See [current evidence](TEST_RESULTS.md).
- [ ] Bootstrap a **genuine, durable, hash-verified** triple session before native gate autostart; no invented `RESTORED`/`ACCEPTED` state, no persistent default yet. Gate currently holds because `/data/m6-deploy/prod` is absent.
- [ ] Prove direct launcher/audio on isolated or read-only test media in a bounded one-shot, then review and exercise production rollback, physical screen and long-run playback before enabling the default marker.

- [ ] Fix native shutdown/reboot: the capless sandbox cannot power off the global system; after a shutdown attempt its player spun at ~100% of one core for hours. Keep shutdown authority in the root supervisor, not in the player. Guarded install, backup/readback, real shutdown and cold-start verification.
- [ ] Verify SD flush/unmount, settings persistence, early-boot guard behavior and rollback on a failed player launch. Never touch user media or publish wireless credentials.
- [ ] Exercise playback across sample rates, basic controls, pause/stop, route/mute and repeated error/restart paths. Fault injection for ALSA START failure before shipping any change.
- [ ] Verify safe critical-battery cutoff and charging with actual readings, not a UI label.

## P1 — function and responsiveness

- [ ] Inventory each screen and action in [FUNCTIONAL_MATRIX.md](FUNCTIONAL_MATRIX.md); test on M6, classify `DEVICE_VERIFIED`, `FAILED`, `BLOCKED`, `NOT_TESTED` or `UNSUPPORTED` with evidence.
- [ ] Measure input-to-render, LVGL handler/frame time p50/p95/p99 and stalls per scenario; investigate remaining synchronous cover/clock/filesystem work.
- [ ] Baseline and A/B idle/playing with display on/off; CPU, scheduler wakeups, RSS/PSS/VmHWM, fd, threads, memory pressure and audio XRUNs. Eliminate regressions rather than just raising the clock.
- [ ] Test Wi-Fi scan/join/forget/reconnect/DHCP and BT discovery/pairing/A2DP with the actual hardware; document kernel-dependent limits.
- [ ] Cycle screens, track changes, library scans, network jobs and boot; run a monitored 24-hour playback only under safe power/temperature conditions.

## P2/P3 — only with measured benefit

- [ ] Expand playable formats, library/playlist/USB/remote/settings regression coverage, validate themes and compatibility with the upstream targets.
- [ ] Evaluate memory, compiler and event-driven optimizations only after an instrumented baseline and isolated A/B; keep a simpler implementation when it meets the criterion.

## Gate for every change

Read the current tree and device; check callers/tests/config; make the smallest reversible fix; host RED/GREEN; build with the M6 toolchain; backup/hash and guarded atomic install; verify real UI/audio/system state and rollback; commit and push; ask chatgpt-use for review of the pushed SHA and the actual measurement. A prior experimental worktree (`m6-upstream-review`) and dirty `port-pinned/main` are **not** part of this branch or deployable until separately evaluated.
