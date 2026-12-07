# Changelog

M6 versions are their own scheme: `v<upstream>-m6-alpha.N`, then `-beta.N`,
`-rc.N`, and only a fully verified build loses the suffix. A pre-release says
what is unverified in its own notes; this file records what changed.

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
