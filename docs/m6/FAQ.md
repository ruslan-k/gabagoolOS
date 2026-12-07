# FAQ

### Will this work on my FiiO M6?

One unit has run it: model `FiiO M6`, board `smdk7270`. Nothing else has been
tried, and there is no installer for a stock device yet - see `INSTALL.md`.

### Is this the official GabagoolOS?

No. It is an independent community port of SmallGaps' GabagoolOS to the M6.
It is not a FiiO firmware and is not affiliated with FiiO. Credits and the
upstream links are in the root `README.md`.

### Can I install an R1 update package?

No. The M6 build routes the update entry point to a stub: it cannot unpack or
install an R1 artifact. Updates for the M6 are not available yet.

### Why do people say the sound does not work?

Because on 2026-12-07 it does not. Seven formats decode, track identity is
correct and the PCM device runs with an advancing hardware pointer, but no
tone has been measured at the jack since 2026-12-05. The open question is in
`BLOCKED_TASKS.md`; it needs a register dump from a stock Android session on
the same unit to settle it.

### Does it touch my music or my card?

The tests use synthetic card images. The player opens the real card read-only
in the sandbox runs described in `TEST_RESULTS.md`. Nothing in this repository
writes to a user's music library.

### Can I go back to Android?

Yes - `RECOVERY.md` covers the key combinations and what to check afterwards.
The bootloader, kernel, DTB, recovery and the `p28` partition are not modified
by any step documented here.

### Which formats play?

MP3, FLAC, WAV, AAC (M4A), Ogg Vorbis, Opus and ALAC are indexed and start
playback on the device. The full matrix, with what was measured for each, is
`FUNCTIONAL_MATRIX.md`.

### Does it support Bluetooth, Wi-Fi, radio, music servers?

The M6 port keeps the upstream code for these, but they have not been
verified on the device. `FUNCTIONAL_MATRIX.md` marks each one; nothing is
listed as working there without a measurement behind it.

### How do I report a bug?

See `CONTRIBUTING.md`. Include the player commit, the artifact SHA256 and the
relevant lines from `sloppy.log`; without those the report cannot be matched
to a build.
