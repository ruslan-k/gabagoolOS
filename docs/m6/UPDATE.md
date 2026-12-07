# Updating GabagoolOS on the FiiO M6

There is **no on-device updater yet**. `sloppy_ota_m6.c` answers every update
entry point with "unsupported" on purpose: there is no M6 package format, and
the R1 updater must never run here. Do not point the device at an R1 release.

## Updating the player binary

The unit runs the player from the internal root. To replace it:

1. Run the preflight from the Android rescue side (or from Linux - it is
   read-only):

   ```sh
   utils/m6-native/m6-install-preflight.sh --device <serial> --updating
   ```

2. Deploy through the candidate pipeline, not by copying over the production
   binary: `utils/m6-hosted/deploy-candidate.sh` takes the new binary, records
   its SHA-256, starts it under the sandbox, and only a passing verdict
   replaces production. Keep the previous binary until the new one has run a
   real track.

   `utils/m6-native/m6-update.sh` does one binary replacement with a backup and
   a read-back; it is dry-run unless `--apply`:

   ```sh
   utils/m6-native/m6-update.sh --serial <serial> \
       --player dist/v1.2.9-m6-alpha.2/rockbox.m6 \
       --sha256 <sha256 from SHA256SUMS> \
       --root /data/local/br --target opt/gabagool/rockbox.m6.candidate --apply
   ```

   It refuses a wrong model or board, a bad sha256, a missing target, less than
   16 MB free and a flat battery unless charging; it verifies the pushed copy
   by sha1 before touching the target, copies the old binary to
   `<target>.bak-<epoch>` and checks that backup's sha1 against the file it
   replaced, renames the new binary into place and reads the sha1 back. A
   read-back that is neither the old nor the new binary restores the backup
   atomically and fails. It says `ALREADY_INSTALLED` and does nothing when the
   target already holds the artifact, and `RECOVERY_REQUIRED` when it cannot
   establish what state the target is in - in that case it stops touching the
   tree and points at the backup instead of guessing. It does **not** run the
   player: a replacement is not a passing verdict.

   Host tests drive it against a fake `adb` (`tests/run-m6-update-test.sh`, 29
   checks: dry run, bad sha, traversal and shell metacharacters in paths, wrong
   model, missing target, missing and flat battery, already-installed, a
   poisoned read-back that must restore, mode preservation, no leftovers).

   The target is explicit on purpose. The same tool installed and then restored
   the candidate tree on the bench unit (`alpha.2` -> `alpha.1` -> `alpha.2`,
   both read-back verified); the production path has not been exercised by it.

3. Verify identity after deployment: the running binary's SHA-256 must equal
   the one you deployed. `sha256sum` is not present on the Android side; use
   the launcher's recorded hash or compare `sha1sum` there with a host-side
   hash of the same file.

## Data compatibility

- Settings and playlists keep their format; new settings get defaults.
- The tag database carries a magic version. The original-release-year change
  moved it to `0x54434811`, which makes an existing database **rebuild itself
  once** on the next scan. That costs a scan, not data.
- Back up `.gabagoolos-m6` from the card before a large jump anyway.

## Rolling back

Keep the previous player binary and the `M6-P28-ROLLBACK` zip. Procedure and
warnings are in [RECOVERY.md](RECOVERY.md).
