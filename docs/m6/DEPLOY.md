# M6 guarded triple deployment

Three files move together and are restored together. Nothing here touches
kernel, DTB, p28, recovery, partitions, media or the power backend.

## Files

- player:     `/data/local/br/opt/gabagool/rockbox.m6`
- launcher:   `/usr/sbin/m6-gaba-launch`
- supervisor: `/etc/m6-gabagool.sh`

All three share the same ownership (`root:root`, mode `0755` for binaries and
`0644` for the script) before and after replacement, so the watchdog can restore
exactly what it backed up.

## Sequence

1. Host copies the installed originals to `$work/old/<name>` and the candidates
   to `$work/new/<name>`, verifies both sets against the recorded SHA-256 list.
2. Host uploads `new/` and `old/` into `/run/m6-deploy-<stamp>` with `umask 077`
   and re-reads every hash on the device.
3. Host starts the device-side watchdog **before any replacement**:
   `/run/m6-deploy-<stamp>/deploy.sh arm <deadline-seconds>`.
   The watchdog does not use PID files: it looks for the content hashes in the
   three target files, keeps them in a loop, and on any mismatch restores the
   original bytes through same-directory temporary files plus `rename(2)`.
   Its own PID is recorded in `/run/m6-deploy-<stamp>/watchdog.pid`, and the
   accept marker `/run/m6-deploy-<stamp>/accepted` is what makes it leave the
   files alone.
4. Host stops only the exact old player process (PID + start time match), waits
   for BusyBox `respawn` to launch the candidate supervisor, and checks
   `GABA_NATIVE_SMOKE_ARMED` plus the first-frame log line.
5. Host writes `accepted` only after those checks pass. Until then the watchdog
   restores the old triple.
6. Accepting does **not** remove the new files: the operator (or a later run)
   can still roll back with `restore`.

## Planned subcommands

- `arm <seconds>` – start the watchdog for `<seconds>` and exit.
- `restore`       – stop the watchdog (if any) and restore the original bytes.
- `accept`        – create the accept marker.
- `status`        – print watchdog state and current hashes.

## Rollback semantics

Restoring writes the original bytes with `cat`, applies `${M6_DEPLOY_MODE-0755}`
(the device has no `stat`, and all three deployed files are `0755`), restores
timestamps with `touch -r`, and renames into place with `mv -f`. A restore is
only reported as done after the three target hashes match the original list
again. The watchdog never sends signals to PIDs it did not start, so a stale PID
can never be signalled.

## Post-deploy verification (device)

- three target hashes equal the candidate list,
- `/run/m6-smoke-request` is present and `/run/m6-power-request` is absent,
- supervisor log contains `GABA_NATIVE_SMOKE_ARMED` and `M6_PRESENT frames=1`,
- PCM state `RUNNING` with an advancing `hw_ptr` during the smoke window,
- SSH still answers with a fresh connection.

The physical screen and audible output stay `UNVERIFIED` until a real display
observation exists. Hardware power-off and reboot stay `NOT_TESTED`.
