# GabagoolOS for FiiO M6

GabagoolOS for FiiO M6 is an independent community-maintained port of the
original GabagoolOS project by SmallGaps and its contributors, built on the
Rockbox music player. It brings the GabagoolOS interface to the FiiO M6 as a
native Linux player hosted on the player's own Android boot.

> Development status: **alpha**. The interface, library and transport run on
> the device, but the analog headphone output is **not verified yet** - see
> [Known issues](#known-issues). Do not treat this as a daily-driver release.

- Original GabagoolOS: https://github.com/SmallGaps/gabagoolOS
- Original website: https://smallgaps.github.io/gabagoolOS/
- Rockbox: https://www.rockbox.org/ - source:
  https://github.com/Rockbox/rockbox

This project is **not** an official FiiO firmware and is not affiliated with
FiiO. Installing it changes how your player boots; read the install guide
before you start.

## What works on the M6

Verified on hardware, with the artifact hashes in `docs/m6/TEST_RESULTS.md`:

- native Linux boot hosted on the stock Android kernel, framebuffer display
  and touchscreen input (physical buttons and gestures are still untested -
  see `docs/m6/FUNCTIONAL_MATRIX.md`);
- library scan into the tag database, and playback start for MP3, FLAC, WAV,
  AAC/M4A, Ogg Vorbis, Opus and ALAC (track identity and a running PCM stream
  confirmed for each);
- play, pause, resume, stop, seek and status over the test channel, plus a
  burst of five commands without a lost one;
- the candidate sandbox: read-only root and card, session lock, SHA-256 checked
  deployment, supervisor-owned cleanup;
- Ogg/Vorbis metadata from the end of the file, including files with large
  trailing tags and files whose tail looks like a page but is not one.

Not yet verified or not working:

- **analog audio out**: the codec is unmuted and the PCM stream runs, but no
  tone has been measurable at the headphone jack - under investigation, see
  below;
- Bluetooth on the M6 radio;
- the phone remote API inside the sandbox (`socket()` is denied by policy);
- the M6 has no software updater; the R1 update path is deliberately absent
  from this build.

## Install

The current installation is for a **stock FiiO M6 with root and ADB already
enabled**, and it provisions an internal Linux root from a prepared image. It
is not yet a one-command stock installer.

- `utils/m6-native/INSTALL.md` - installation and rollback
- `utils/m6-native/README.md` - how the boot selector works

Read `docs/m6/BLOCKED_TASKS.md` and `docs/m6/KNOWN_ISSUES.md` first. Back up
your card and the stock boot image; the procedure keeps a rollback path, but
only you can decide the risk.

## Build

The player is cross-compiled with a buildroot toolchain and the simulator is
built in a container. Both are described in `docs/m6/SIMULATOR.md`; the short
version:

```
# ARM player (buildroot toolchain at output/host/bin)
make -C m6-arm-active -j8

# simulator, headless (no display is opened)
podman run --rm -v "$PWD/..":/w:z -w /w/gabagoolos/sim-build \
    localhost/m6-gabagool-ubuntu:22.04 make -j8
```

Host regression tests:

```
bash tests/run-all-host-tests.sh
```

They include the Ogg metadata regression, the OTA guard (the M6 build must not
contain the R1 updater), the power-profile format test and the sandbox and
transport tests that do not need a device.

## Known issues

- **No confirmed sound from the headphone jack.** The DAC registers read
  unmuted with volume at maximum, the I2S clocks run at 256fs/64fs, PCM is
  `S16_LE/44100` and the jack is detected, yet no tone is measurable at the
  output. The next diagnostic is comparing the codec register file against the
  stock Android side while it plays.
- `sloppy_ota_m6.c` disables updates entirely: there is no M6 update package
  format yet, and the R1 one is not accepted.
- The phone remote cannot open a socket inside the candidate sandbox.

## Documentation

- `docs/m6/` - M6 status: `PROGRESS.md`, `BACKLOG.md`, `BLOCKED_TASKS.md`,
  `FUNCTIONAL_MATRIX.md`, `TEST_RESULTS.md`, `KNOWN_ISSUES.md`,
  `SIMULATOR.md`, `POWER_PROFILE.md`, `UPSTREAM_SYNC.md`
- `docs/m6/BUILD.md`, `COMPATIBILITY.md`, `TROUBLESHOOTING.md` - building,
  what is verified on the M6, and the questions that come up first
- `CHANGELOG.md` - what changed in this fork, per M6 version
- `docs/m6/USER_GUIDE.md` - how the player behaves today, controls, settings,
  what is deliberately not there
- `docs/m6/INSTALL.md` - why there is no installer for a stock M6 yet
- `docs/m6/FAQ.md` - short answers, including the audio question
- `docs/m6/UPDATE.md` - updating the player and data compatibility, including
  `utils/m6-native/m6-update.sh` (dry run, verified backup, read-back)
- `docs/m6/RECOVERY.md` - getting back to Android, physical rollback
- `docs/m6/SECURITY.md`, `docs/m6/CONTRIBUTING.md` - reporting and the rules
  for device work
- `docs/upstream/README-1.2.9.md` - the original upstream README, kept for
  reference; R1 instructions there do not apply to the M6

## Credits and acknowledgements

GabagoolOS for FiiO M6 is an independent community-maintained port of the
original GabagoolOS project by SmallGaps and its contributors, built on the
Rockbox music player. Huge thanks to the original GabagoolOS developers, the
Rockbox community, sloppyjoo, WillNHT, bahusoid, and everyone whose work made
this port possible. This project would not exist without their excellent work.

The port also builds on the FiiO M6 stock kernel, the Rockbox hosted
infrastructure and LVGL 9. Full component credits and licences are in
[NOTICE.md](NOTICE.md).

## Licence

GNU General Public License, version 2 or (at your option) any later version.
The full text is in `docs/COPYING`. Source for every binary we publish is this
repository at the tag named in the release notes.
