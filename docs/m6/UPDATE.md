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
