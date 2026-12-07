# Installing GabagoolOS on a FiiO M6

**Status on 2026-12-07: no supported installer for a stock M6 exists yet.**

This file exists so nobody has to guess. It says what is verified, what is
not, and why the repository does not ship an install script today.

## Why there is no installer yet

Three things are missing, in order of importance:

1. **The analog output does not play.** Every format decodes and the PCM
   device runs, but no sound has been confirmed at the jack since 2026-12-05.
   Installing a player whose only output is silent would waste the owner's
   time. See `BLOCKED_TASKS.md`.
2. **The production deployment triple is NO-GO.** `DEPLOY.md` documents a
   design whose blockers are listed at the top of that file: the transaction
   state lives on tmpfs, and the installed gate is older than the design. It
   is a design document, not a recipe. Do not follow it.
3. **Only one prepared unit has ever run this port.** The port has been
   exercised on a single M6 whose root filesystem was prepared by hand. A
   stock unit needs a root path, a partition layout check and an install
   transaction that has been read back and rolled back on hardware. None of
   that is proven.

The fail-closed preflight (`utils/m6-native/m6-install-preflight.sh`) and its
host tests are ready and run against a real device, but a preflight is a gate,
not an installer.

## What is verified

- The candidate sandbox starts the player on a prepared unit, with a synthetic
  FAT card, and exits cleanly; the production binary is never touched.
- Recovery: `RECOVERY.md` describes returning to Android, including the
  physical key combinations.
- The preflight refuses the wrong model, an unprepared root, a low battery, a
  missing rollback archive and too little space in `/cache`.

## If you are working on the installer

The order that avoids bricking a unit:

1. Prepare root on a spare M6, not on the unit you listen to.
2. Take a full backup and record its SHA256 before anything else.
3. Prove readback: install the same bytes twice and compare hashes on the
   device, not on the host.
4. Prove rollback on hardware: interrupt an install deliberately and confirm
   the original three files are back.
5. Only then write the user-facing steps, with the exact firmware version the
   checks were made against.

Until steps 3 and 4 are done on hardware, any instruction that writes to
`/data/local/br/opt/gabagool/`, `/usr/sbin/m6-gaba-launch` or
`/etc/m6-gabagool.sh` stays out of this repository.

## Where the status lives

- `PROGRESS.md` - what changed and what is running
- `BLOCKED_TASKS.md` - the audio P0 and the installer gate
- `COMPATIBILITY.md` - the one model, board and firmware this port targets
- `RECOVERY.md` - getting back to Android
