# Changelog

M6 versions use a stable `v<upstream>-m6` name; only a fully verified build is
published. The alpha sections below are historical evidence of withdrawn
pre-releases, not download links.

## v1.6-m6

Stable. See `MANIFEST.txt` in the package for the exact source commit and
player sha256; `SHA256SUMS` verifies the artifact.

Changed:
- Bluetooth is a feature with a supervisor behind it: the switch starts and
  stops the A2DP source, the player's PCM reaches the stack, and picking a
  device in the list connects to *that* device rather than the last one written
  by hand. Switching off leaves no process and no audio tap behind.
- Wi-Fi answers from the UI: one broker owns the socket, the supplicant client
  it launches actually exists, and `status`/`scan` return in about a second.
  The unit's SELinux policy blocks the supplicant from replying to a root
  client; one `allow wpa magisk unix_dgram_socket { sendto }` rule covers it and
  is re-applied at boot with SELinux left `Enforcing`.
- Frame pacing on the running screen, measured rather than guessed: `present()`
  waited on the previous buffer's fence after submitting (avg 9.6 ms, 95% of
  frames over 2 ms) and only returned `EBUSY` for the buffer it was about to
  write. Waits now happen at the point of reuse: p50 16→15 ms, p95 50→17 ms,
  slow frames 24-32%→8-10%.
- The install preflight sizes by the unpacked tree, not the compressed archive.
  The archive is 23.5 MiB unpacking to 235.7 MiB, so the old formula understated
  the need 8x and would have passed an install that filled `/cache` to zero.
- SSH to the unit's own root over Wi-Fi, key-only, surviving reboot. Two boot
  failures are fixed: the chroot's proc/sys are mounted before the server
  starts, and the server is detached from the Magisk script, which reaps its
  process group on exit.
- The player reports how a child died (`M6_DEATH` with `si_code` and sender),
  which is how the "dies at frame 700" report was traced to a `PDEATHSIG`
  kill rather than a crash.
- `M6_PERF_STATS=1` restores the frame-pacing instrumented build; a normal
  launch pays no clock reads for it.

Known limitations:
- No per-feature battery figures. The gauge repeats to ±3 units over seconds
  but moves 55-61 between identical states minutes apart, and a pinned core
  moves it by 6, so no ranking is published and CPU time is not offered as
  battery evidence. `docs/m6/POWER_PROFILE.md` has the numbers and the reopen
  condition.
- Not installable from a stock unit: `/cache` has 29408 KiB free against the
  479 MiB an install needs, because the partition already holds the live root.
- Bluetooth and Wi-Fi share one radio; coexistence is unmeasured.

## v1.2.9-m6-alpha.5 - 2026-12-08

Pre-release. See `MANIFEST.txt` in the package for the exact source commit and
player sha256.

Changed:
- Hide apps and games, ported from upstream 1.5: `apps.txt` keeps the existing
  order, then a `-` line, then the hidden ids. An older reader stops at `-`, so
  it still reads a valid order. In "Arrange apps and games", the eye button or
  a row tap hides an app; a hidden app is drawn dimmed there and skipped on the
  home screen. The host test covers the old and new file formats, round-trip,
  duplicates, out-of-range ids and a too-small buffer; the simulator test hides
  Files, restarts, and shows it still hidden. The UI path is HOST_VERIFIED, not
  DEVICE_VERIFIED.
- Test command channel: a take is truncated before it is unlinked, and an
  empty or undeletable take no longer blocks the next command. One tap used to
  be replayed many times, which also made the hide toggle appear to do nothing.
  `run-cmd-channel-test.sh` proves one command runs once and a two-line burst
  runs twice.
- Test infrastructure: simulator tests wait for the generated library instead
  of assuming a fixed scan time, tolerate a slow runner in the art-scaled wait,
  and stop a simulator that ignores TERM.

Analog output, physical mute, the M6 installer/recovery path and a full
playback soak remain unverified; this stays a pre-release.

## v1.2.9-m6-alpha.4 - 2026-12-08

Pre-release. See `MANIFEST.txt` in the package for the exact source commit and
player sha256.

Changed:
- Volume safety: 0 % now reaches `PCM_MUTE_LEVEL` (-740 cb on this codec), the
  driver clamps to the codec's own range, and `postinit` starts silent instead
  of at a cached zero. A saved level above `volume_limit` is clamped before the
  first DAC write, and malformed `INT_MIN` saved values are clamped before the
  whole-dB-to-centibel multiply (which would otherwise wrap to 0 dB). Volume is
  applied before balance so the zero-initialised prescaler cannot run at full
  scale. Host tests cover the mute boundary, the 101-position mapping, the
  saved-limit boot path and both `INT_MIN` cases; a live simulator sweep of all
  101 positions is monotonic with no gap larger than one position.
- Power profiler: each sysfs node is read in its confirmed unit (9000 uA is
  9 mA), raw uV/uA stay beside the converted columns, missing nodes stay empty,
  discharge energy is accumulated in mWh, and the player is identified through
  the supervisor's launcher. The host test passed three runs in a row.
- Correctness: command files are taken by `rename()` and read whole, a take
  left by a crash is replayed, and bad-track recovery counts real codec/load
  errors instead of manual skips or valid short tracks.

Independent review caught an interim dB/centibel regression before this
release; the centibel boundary is the tested one. Physical mute and analog
output remain unverified, so this stays a pre-release.

## v1.2.9-m6-alpha.3 - 2026-12-08

Pre-release. Player binary sha256 `125ed75e...`, 11 427 036 bytes, commit
`2293954`.

Changed:
- Dark idle: the coin warm-up no longer paints into a blanked panel. Matched
  A/B, main thread, 20 s window: 227 ticks (11.4 %) -> 123 / 115 ticks
  (6.2 % / 5.8 %); with the timer removed entirely 120 / 120, which shows the
  gate is what moved it. Dark idle overall ~16.4 % -> ~11 % of a core.
- `status` reports `loops` and `wait`: the idle loop can be measured without
  the probe's logging slowing it down.
- `m6-update.sh` sets and verifies `uid 0` / mode `755` (the launcher refuses a
  player it does not own), is fail-closed on unreadable storage and battery
  telemetry, validates paths, verifies the staged copy, restores atomically
  and says `RECOVERY_REQUIRED` instead of guessing.
- Documentation: `USER_GUIDE.md`, this changelog, README links; suspend
  documented as blocked with the evidence and the staged path.

Playback after the change, same build: `play 0` -> `flags=1`, `pos=1699 ->
3762` of `len=5041`, normal end of track.

## v1.2.9-m6-alpha.2 - 2026-12-08

Pre-release. Player binary sha256 `c2be6033...`, 11 427 036 bytes, commit
`a959f93`.

Changed:
- The test command channel is closed unless a candidate session marks itself or
  a debug run sets `M6_CMD=1`; the launcher clears both marks before starting a
  player, and a failed `setenv` aborts the session instead of silently running
  without the channel.
- The soak monitor understands an idle run: `SOAK_MODE=idle` stops treating a
  closed PCM as a failure while keeping the fault, thermal and battery aborts.
- `status` reports the loop counter and the last wait, so a loop rate can be
  measured without the probe's own logging changing it.
- The update tool `m6-update.sh` replaces one binary with a verified backup and
  a read-back, sets the uid/mode the launcher requires, and refuses unreadable
  telemetry instead of guessing.
- Documentation: install, update, recovery, user guide, power profile, upstream
  sync state, and a test-results log that records failures as well as passes.

Known limits, unchanged:
- Analog audio is not confirmed: the digital path to the DAC is proven, no tone
  has been heard.
- No universal installer; installation still needs a prepared environment.
- Settings persistence in a production session is untested.
- 24-hour playback soak, gapless, chained Ogg and suspend/resume are not done.

## v1.2.9-m6-alpha.1 - 2026-12-07

Pre-release. First public artifact of the M6 port: library scan, seven formats
indexed and started with PCM running, display and touch, battery telemetry.
Audio unverified, installer absent, updater not yet built.
