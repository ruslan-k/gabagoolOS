# M6 progress / resume checkpoint

**Stage:** baseline and P0 shutdown diagnosis; **not complete**. Working branch `sync/1.2.9-m6` in `/home/ruslan/m6-build/gabagoolos/port-active` (clean worktree created independently from earlier dirty experiments). Starting remote SHA `e4e41756d6e87391cc223215a1dc90bd47ba840b`; latest known installed binary SHA `cb0bb3c94d30909f83fa16fe89f19452382c8738c6b68915a9a5e96aa878e231`. Git author/committer must be `Ruslan K. <ruslan-k@users.noreply.github.com>`.

## Evidence and decisions (2026-12-06)

- Native M6 boot `bd67f010-4a1d-4811-a45d-2e9340135a83`, SSH via pinned ADB forward. Exact PID 27823 is stuck after a power-off attempt, with panel dark and PCM stopped; read-only 12.15-second baseline measured 99.8% of one core, RSS 19,480 kB, HWM 21,548 kB, 4 threads and 9 fd. Raw snapshot host-local `~/.hermes/cache/scratch/m6-baseline-20261206.json`.
- chatgpt-use first consultation `m6-baseline-review-20261206-0858` reviewed remote `e4e41756`: suspected PCM START error path. Follow-up `m6-shutdown-p0-review-20261206-0930` reviewed physical observations and source: recommended root-supervisor exit-status handoff (80/81), no additional privileges, checked SD flush/unmount, terminal no-respawn state and early-boot watchdog review. Advice is independent review, **not** hardware validation.
- Current source `system-fiio-m6.c` invokes `system("poweroff")` inside the capless private PID namespace, then `while(1)`; launcher already relays child exit codes. Root `m6-gabagool.sh` has an existing wait-and-cleanup path. Preserve other dirty worktrees (`port-pinned/main` and scratch `sync-1.2.9-m6-bdff689`) untouched.

## Next safe actions

1. P0 shutdown candidate in this worktree: host test `python3 -m unittest discover -s utils/m6-native/tests -p 'test_*.py' -v` (5 tests green), `sh -n utils/m6-native/m6-gabagool.sh` and isolated `make -C /home/ruslan/m6-build/gabagoolos/m6-arm-active -j4` (candidate hash `4d190872cf6eae5976a9d559974b6d32c42fb6ae49f72b0c70ae2864d1ccaa1f`). Commit/push and ask chatgpt-use to review this *new* SHA before install.
2. Back up the real player and supervisor to the host, stage atomic replacements with SHA-256 readback and an independent restore/watchdog, then test via exact process restart; observe a real first frame and healthy idle before attempting actual shutdown. Check early watchdog status. On failure restore exact preimages.
3. After hardware verification commit/push measured results and request chatgpt-use re-review with new SHA/diff. Then address PCM START and the remainder of the functional/performance matrix. Never mark a 24-hour test complete without an actual monitored 24-hour run.

**Safety:** no p28/kernel/DTB/recovery/bootloader/raw eMMC writes. No copied Wi-Fi PSK or pairing token. Do not truncate a live player log or open `/dev/graphics/fb0` while it owns the display.
