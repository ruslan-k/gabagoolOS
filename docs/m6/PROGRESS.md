# M6 progress / resume checkpoint

**Stage:** baseline and P0 shutdown diagnosis; **not complete**. Working branch `sync/1.2.9-m6` in `/home/ruslan/m6-build/gabagoolos/port-active` (clean worktree created independently from earlier dirty experiments). Starting remote SHA `e4e41756d6e87391cc223215a1dc90bd47ba840b`; latest known installed binary SHA `cb0bb3c94d30909f83fa16fe89f19452382c8738c6b68915a9a5e96aa878e231`. Git author/committer must be `Ruslan K. <ruslan-k@users.noreply.github.com>`.

## Evidence and decisions (2026-12-06)

- Native M6 boot `bd67f010-4a1d-4811-a45d-2e9340135a83`, SSH via pinned ADB forward. Exact PID 27823 is stuck after a power-off attempt, with panel dark and PCM stopped; read-only 12.15-second baseline measured 99.8% of one core, RSS 19,480 kB, HWM 21,548 kB, 4 threads and 9 fd. Raw snapshot host-local `~/.hermes/cache/scratch/m6-baseline-20261206.json`.
- chatgpt-use first consultation `m6-baseline-review-20261206-0858` reviewed remote `e4e41756`: suspected PCM START error path. Follow-up `m6-shutdown-p0-review-20261206-0930` reviewed physical observations and source: recommended root-supervisor exit-status handoff (80/81), no additional privileges, checked SD flush/unmount, terminal no-respawn state and early-boot watchdog review. Advice is independent review, **not** hardware validation.
- Current source `system-fiio-m6.c` invokes `system("poweroff")` inside the capless private PID namespace, then `while(1)`; launcher already relays child exit codes. Root `m6-gabagool.sh` has an existing wait-and-cleanup path. Preserve other dirty worktrees (`port-pinned/main` and scratch `sync-1.2.9-m6-bdff689`) untouched.

## Next safe actions

1. Inventory menu constructors/settings in `FUNCTIONAL_MATRIX.md` without pretending all options have been exercised.
2. Add a minimal 80/81 handoff in the M6-only system glue and native root script. Host mock tests for 80/81, non-magic/signal statuses, failed unmount/backend and no respawn. Review every `power_off`/`system_reboot` caller; no changes on other devices.
3. Build an isolated ARM32 M6 candidate from this exact branch (do not reuse the `port-pinned` object tree). Back up the real player and supervisor to the host, stage atomic replacements with SHA-256 readback and an independent restore/watchdog, then test via exact process restart; observe a real first frame and healthy idle before attempting actual shutdown. Check early watchdog status. On failure restore exact preimages.
4. Commit/push each verified stage and request chatgpt-use re-review with new SHA/diff and physical output. Then address PCM START and the remainder of the functional/performance matrix. Never mark a 24-hour test complete without an actual monitored 24-hour run.

**Safety:** no p28/kernel/DTB/recovery/bootloader/raw eMMC writes. No copied Wi-Fi PSK or pairing token. Do not truncate a live player log or open `/dev/graphics/fb0` while it owns the display.
