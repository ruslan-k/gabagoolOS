# M6 known issues and limits

Statuses are `VERIFIED` (meaning `DEVICE_VERIFIED` — observed on the M6), `FAILED`, `BLOCKED`, `NOT_TESTED`, `UNSUPPORTED`; host-only results live in [TEST_RESULTS.md](TEST_RESULTS.md). Absence of a test is not an unsupported hardware feature.

## Current state (2026-12-07)

- The player runs on the M6 from the internal root; playback, the library scan,
  the seven indexed formats, the transport verbs and the sandbox lifecycle are
  `DEVICE_VERIFIED`. Latest candidate: `99f2ec8` (sha1).
- **Analog output is silent** (`BLOCKED_EXTERNAL`): PCM runs, `hw_ptr` advances,
  the codec's mute register is off, the volume registers are at maximum, and no
  tone reaches the jack. Settling it needs a codec register dump while stock
  Android plays, which needs the unit switched to stock - not done without the
  owner's consent. Everything already excluded is in [PROGRESS.md](PROGRESS.md).
- No on-device updater: the R1 update path is compiled out and answers
  "unsupported" (`DEVICE_VERIFIED` by source routing and artifact strings).
- The tag database magic moved to `0x54434811` with the original-release-year
  change; an existing database rebuilds once on the next scan.
- 24 h soak, installer-on-stock verification and a battery-rundown baseline are
  still open.

## History

Everything below describes earlier revisions. It is kept because each entry
records a defect that was found the hard way and several fixes still shape the
code. [PROGRESS.md](PROGRESS.md) and [TEST_RESULTS.md](TEST_RESULTS.md) say what
is true now.

## P0

- `VERIFIED` One-shot selector handoff works with root-owned **0600** `boot-once`; 0644 caused an early Android fallback at the second `private_file()` check. Read-only p28 dump confirms selector `/init`, so no p28 changes are required. See the latest [progress](PROGRESS.md).
- `BLOCKED` Current native boot gate has **no `/data/m6-deploy/prod` session/manifest**. Linux starts but gate correctly refuses to launch a player; the one-shot watchdog returns to Android after ~180 s. Do not fabricate a terminal session or enable a 0600 persistent-default marker. A safe bootstrapping/acceptance and rollback protocol plus direct player proof are required.
- `NOT_TESTED` Installed boot-accepted marker fix `d7ddd9d` on a launched player: the latest one-shot only exercised the selector and fail-closed gate. Physical audio/screen and long-term run remain open.
- `VERIFIED` (host sandbox only) Review found that prod CLI rejection did not stop a manually injected `accept.req` in the watcher. Test demonstrated the bypass before a one-condition fix and passed after; **75/75** full host tests. The fix is not device-installed and production use is still NO-GO.
- `VERIFIED` (source/host test only) The installed 210 s guard accepts an empty/corrupt `/run/m6-boot-accepted` merely because the file exists. Source now requires the exact marker; 76/76 host tests pass, but the carrier still has the earlier guard until a separately reviewed, backed-up install. The p28 selector's independent 180 s watchdog remains the primary fallback.
- `BLOCKED` (P1, guard) Source guard now requires the per-boot ready marker, but it still reboots even if `rm -f /etc/m6-gabagool-default` fails, unlike the selector which parks on unlink failure. Must be fixed before any persistent default; installed carrier guard is unchanged.

Entries below describe earlier revisions; check [PROGRESS.md](PROGRESS.md) for live state.

- `FAILED` **Boot gate currently installed but not executed:** `/etc/inittab` will enter the `ae8af513…` brain / `0f6a8f7f…` gate on next boot. Independent review of commit `2a0e930` found that normal gate waits are counted as failures, causing a false permanent `SUPER_HOLD`, and the brain can restore only one supervisor without locks or hashes. Fixed scripts in pushed commit `0488295` passed 53/53 host tests and an isolated `/run` hardware drill, but are **not yet installed**. Reboot remains **NO-GO** until installed and verified.
- `BLOCKED` **Deploy state disappears across reboot:** `/run` is tmpfs on the M6, whereas production state/journal/backups currently default to `/run/m6-session/prod`. An interrupted triple could be mixed and appear clean after reboot. No production deployment is permitted until the state/backup is persistent and gate verifies it; initial old supervisor also does not honor deployment STOP and the current lock order prevents acquiring DEPLOY before STOP.
- `FAILED` **Installed player/supervisor mismatch:** player `a376a886…` contains exit-80/81 shutdown handoff, but installed supervisor `06ed6338…` does not handle those codes; shutdown from the UI cannot be claimed functional. The candidate supervisor arms `/run/m6-smoke-request` and intentionally refuses actual poweroff even after install. Do not attempt real shutdown until the safe handoff is complete and remote power-on/recovery is proven.
- `FAILED` **Installed old code: power off leaves a running dark player at ~100% of one CPU core.** On boot `bd67f010-4a1d-4811-a45d-2e9340135a83`, player PID 27823 remained 4+ hours after `power: off, the card let go` and `M6_DISPLAY_CLOSED`. It is capless and runs as PID 1 in a private namespace; `system-fiio-m6.c:power_off()` calls `system("poweroff")` and unconditionally spins afterward. The candidate root handoff presented a software first frame on M6, then was automatically rolled back (exact old hashes verified); actual power request, SD cleanup, and cold start remain untested. Failure reason at syscall/PMIC level is inferred; an actual syscall trace was not taken.
- `BLOCKED` Early power request before a first frame may fail to unmount the SD or fail in the power backend, then enter hold with no accepted ready marker; the p28 selector at 180 s and secondary guard at 210 s can still disable native default and reboot. Source analysis confirmed the gap; the installed old pair is unaffected by this not-yet-deployed handoff, but a future deployment needs a safe policy. No boot partition changes are permitted. Physical poweroff is also blocked until an independent way to turn the M6 on again is verified.
- `NOT_TESTED` Launcher timeout cleanup on the *real* long-lived M6 player. An isolated test-only PID-namespace init on M6 did verify that the candidate launcher signal/wait routines kill/reap a TERM-ignoring PID 1 and that parent SIGKILL triggers PDEATHSIG. It did not execute the player or install the new launcher/supervisor, so it is not production timeout validation. The currently installed launcher is still the old `e661581d...` version.
- `NOT_TESTED` FAT32 remains mounted after the stuck player exits its screen; clean unmount and persistent settings/metadata must be checked before physical shutdown.

## P1

- `VERIFIED (host, 244827f)` An Ogg (`METADATA_BLOCK_PICTURE`) cover's `albumart.size` is the picture's own length in base64 letters; it used to be everything from the picture's start to the end of the comment, i.e. the following tags too. A block whose declared length does not fit its comment in base64 letters is not announced. A block declaring zero bytes or more than its comment holds is not announced. A large cover is still announced and still read by the consumer from the file — `id3->path` caps only what the tag reader parses, not the cover. Device not tested.

- `FAILED` (historical, fix not validated for shutdown) **After a shutdown request the old player kept running hot.** PID 15393 remained `R` after `M6_DISPLAY_CLOSED`, with the other three threads waiting in `futex`/`sigtimedwait`. The source contained cooperative waits in `shutdown_hw()` and `system("poweroff")` in a capless PID namespace; the *exact* hot loop was not captured with a stack trace. The replacement player `a376a886…` skips the M6 cooperative shutdown waits and is installed, but actual poweroff was not attempted. Do not claim the root cause or shutdown is proven. The earlier 23-second CPU bursts and >100% estimates arose from non-comparable snapshots, not a verified periodicity.
- `VERIFIED` Historical CPU context: the old stuck player was dominant; `m6-bt-service.sh` and `kworker` also consumed CPU. New player idle 20-second sample: 4 threads, RSS ~11 MB, 1,192 ms main-thread CPU with 2,001 voluntary context switches; this is consistent with a paced UI loop, not proof of its physical responsiveness.
- `BLOCKED` **Root storage headroom is uncertain, not proven 100% full:** an earlier shadow drill under `/data` got `ENOSPC`, while a later 512 KiB write probe on the live ext4 root succeeded after deleting stale logs. `du -skx /` showed ~126 MB allocated, but neither `du` nor a single write proves durable free space for two 11 MB backup/staging copies. Probe real capacity before production deployment; do not repeat a failing `/data` drill without new evidence.
- `VERIFIED` microSD `/run/m6-sd` is mounted `vfat` with `noexec`; a drill script stored there must be invoked as `sh <file>`, not as an executable. The root `/` is ext4 and is a separate mount.

- `FAILED` PCM START error branch sets `started=true` even when ioctl START fails (`pcm-m6.c`); confirmed by source, not yet fault-injected on the actual device. A minimal stop path must be tested in isolation and on hardware.
- `NOT_TESTED` Full sample-rate switching, gapless, USB mode, Bluetooth pairing/A2DP, saved Wi-Fi reconnect, line-out, battery critical path, large library memory usage and all static/dynamic menu actions. Some unsaved experiments in other worktrees should not be treated as fixes.
- `NOT_TESTED` UI latency percentiles, frame-time distribution, healthy idle CPU, current/energy, PSS slope and 24-hour uninterrupted audio. A prior runtime log showed >100 ms handlers and a 1002 ms stall, but no complete before/after distribution.

## Hardware / access constraints

- `VERIFIED` ADB shell cannot execute `/system/bin/sh` in native Linux (`Permission denied`); use pinned SSH through USB ADB forward for read-only observations. This is not evidence that the ADB transport is broken.
- `VERIFIED` Stock Linux kernel 3.18, ARM32 musl player in a capless PID/mount sandbox; it cannot directly issue a privileged global shutdown. A narrowly checked root supervisor request is required. This is a design constraint, not a reason to expose raw devices or grant `CAP_SYS_BOOT`.
- `NOT_TESTED` Unsupported features must be based on a concrete kernel/device probe before any UI item is classified `UNSUPPORTED`.
- `BLOCKED` (P0) **No sanctioned physical playback path.** Gate requires a committed triple in `/data/m6-deploy/prod` (absent), prod accept is disabled, and the supervisor binds the physical SD, so a test loopback cannot be isolated. A `/run`-only bounded smoke mode is required before any player test; do not fake a session, launch the supervisor directly, or switch the default marker.
- `VERIFIED` (host test + compile) The UI no longer waits unboundedly for a cover decode without the art thread: it gives up after 2 s (`ART_WAIT_SLEEPS`) and the cover finishes on a later collect. Not measured on device.
- `BLOCKED` (P1, memory) Ogg/FLAC-comment covers allocate up to 8 MiB before any size check and keep that buffer while asking stb_image for the decode dimensions; the guard compares free RAM, not the M6's DMA zone, so it can pass the check and still fail to allocate. Needs an incremental reader to fix properly; workaround exists (no crash, the cover is retried).
- `VERIFIED` (source + host test) FLAC PICTURE parsing and Ogg base64 decoding no longer walk past the buffer on malformed input; both were reachable from a plain file lying on the card. Device playback with such files untested.

## 2026-12-07 — bootanimation drew over the player (fixed) and the display tap

Two facts that cost a reboot each and should not be rediscovered.

**The FiiO logo flickering over the player was `bootanimation`.** The player and
Android's boot animation both paint `/dev/graphics/fb0`. `m6-hosted-run.sh` stops
the framework but leaves `init.svc.bootanim` running, so the logo landed on the
player for single frames — 10 jumps in 25 s measured from host camera capture,
peak frames a solid white rectangle. Fixed in `utils/m6-hosted/start-player.sh`
with `setprop service.bootanim.exit 1`. `stop bootanim` is *not* a substitute: it
blanks the panel too (mean luminance 0.5 with the player still presenting).

**Reading `/dev/graphics/fb0` reboots the device.** Both attempts produced
`SCSC_PANIC_ORIGIN_FW` / `mxman_start: fw_init() failed -11`. `screencap` is not
an alternative either — SurfaceFlinger is stopped, so it hangs. The only safe way
to see the panel is the host camera (`/dev/video1`, Brio 101, 1920x1080).

**The panel has its own off switch.** `android sys.boot_completed` and
`settings put system screen_off_timeout` are irrelevant once the player owns the
display; the panel is gated by `/sys/class/backlight/pwm_backlight/bl_power`
(4 = off, 0 = on). `brightness` can read 255 while the panel is dark. Wake with
`echo 0 > .../bl_power` before any capture.

## 2026-12-07 — decode fuzzer runs on Linux (resolved)

`apps/sloppy/tests/run-decode-fuzz.sh -n 3` now exits 0 on this host:
"ok decode/: 6 files that once crashed or hung".

The blocker was `undefined reference to CONVOLVER_proc_db_entry`. The R1 config
header (`hibyr1.h`) sets
HAVE_SLOPPY_UI, so the DSP proc database names CONVOLVER, but
apps/sloppy/sloppy_ir_dsp.c is not among warble's objects.

What does not work, so nobody retries it:
- `-UHAVE_SLOPPY_UI` in GCCOPTS: DEFINES expands after GCCOPTS in
  `CFLAGS = $(INCLUDES) $(DEFINES) $(GCCOPTS)`, so config.h re-defines it.
- Rebuilding dsp_core.o by hand and `ar r` into librbcodec.a: make rebuilds the
  object afterwards and the archive goes back.

What works: `lib/rbcodec/test/warble.make` links an optional
`$(WARBLE_EXTRA_OBJ)`, empty by default so a normal build is unchanged. The fuzz
script compiles sloppy_ir_dsp.c, sloppy_ir.c and sloppy_conv.c with the flags
make prints for dsp_core.o, adds stubs for `sl_log()` and `sl_net_card_root()`
(pulling in sloppy_net.c, 5.7k lines, is not worth it for a metadata test) and
passes them through that variable.

Two fixtures still need macOS to generate (`afconvert`), so they are skipped here.

## NOT_A_DEFECT — flac picture data length is not validated

Rejected after trying it. `parse_flac_album_art()` does not compare the picture
data length against `bytes_read`, and adding that check breaks
`run-vorbis-cross-page-test.sh`: its big-picture fixture declares 40 000+ bytes
while the buffer holds only the block header, which is what the metadata reader
actually hands over. Validating there would drop album art for large pictures.
The function's contract is "where the length field starts", not "the data is
here". Reverted; the suite is 14/14.


## Physical audio check (camera microphone) — 2026-12-07

Method: the M6's jack feeds headphones lying next to a USB camera
(Logitech Brio 101, ALSA `hw:2,0`). `arecord` records while the player runs a
synthetic tone; a Goertzel scan of the recording must show the tone's
frequency well above the noise floor.

Result: **no tone reached the microphone in any capture**, and the user
confirmed the same by ear. Two causes were found and one of them is ours:

* **`Master Playback Volume` is inverted on this DAC.** `audiohw-m6.c`
  documents it: `0 = loud, 255 = mute`, and its stock route leaves it at 15.
  Setting it to 255 (done while probing the mixer) mutes the player completely —
  PCM keeps running, `hw_ptr` keeps advancing, silence comes out. Never write
  255 there; the volume a listener hears comes from Rockbox's software volume.
* **The M6 has no loudspeaker.** With the jack empty the codec still streams
  into an unloaded output: every "PCM RUNNING, no sound" reading in that
  session was an unplugged-jack measurement, not a decoder defect.

So the physical layer is still unproven, not broken: the test needs the
headphones plugged into the M6 and a cup held at the microphone, or a phone
recording of the cup. Expected tones: MP3 440 Hz, FLAC 554 Hz, ALAC 1760 Hz.

## Library on a fresh card: 0 songs on the M6, same bytes parsed in the simulator

A card holding a single Ogg Vorbis file gives `library read finished: 0 songs`
on the device, while the simulator prints `Read metadata for
/Music/t5-vorbis.ogg` for the identical bytes. The metadata parser is therefore
never reached on the device: temporary counters placed in `apps/tagcache.c`
(the readdir loop, `tagcache_init`, `tagcache_is_usable`) produced no output at
all on the device, either on stderr or in a file under the session's `$HOME`,
so the scan path is not running there. Instrumentation was reverted; the
candidate binary is again `00476c84…`. Not yet localized: the next attempt
should verify the device's init path (does `init_tagcache()` run at all, and
does the tagcache thread start) rather than the parser.

### Tried: a test-only `playfile <path>` command verb (reverted)

Goal was to start one file by path through `playlist_create()`/`playlist_start()`
so a format could be checked without a database. Three variants were built and
run on the M6; every one ended with a corrupt track name:

```
cmd: playfile /Music
track: /\xff\xfeZ\x01
state: SETUP
```

The PCM never left SETUP, so the file was not played in any variant. Variants
tried: splitting the path into dir + name, passing the whole path relative to
`/`, and making the command buffer `static`. The verb was removed again; the
command buffer stayed at 128 bytes because 24 silently truncated any argument
longer than a verb. A track can still only be started through the database
(`play <index>`), which stays the verified path (FLAC, 2026-12-07).

### Ogg is dropped before the parser, not by it

A synthetic image holding one Ogg Vorbis file and (added by hand) one MP3 was
scanned on the M6. The library reported `1 songs` and `play 0` started
`/Music/t-mp3.mp3`; the Ogg was never indexed, in the same directory, on the
same card, in the same pass. Two temporary prints at the top of
`get_ogg_format_and_move_to_comments()` (both `sl_log()` and `fprintf(stderr)`,
confirmed present in the binary with `strings`) never fired, so the Ogg is
dropped **before** the metadata reader runs — the parser is not the suspect.
The scratch `database_*.tcd` files are still 36 bytes (header only) minutes
into a session, so the count comes from the in-RAM scan and not from a
committed database; judging the library by those files alone misleads.

The simulator reads the same bytes (`Read metadata for /Music/t5-vorbis.ogg`).
Next step, if this is picked up again: compare the compiled `audio_formats[]`
table and `probe_file_format()` behaviour between the ARM and simulator
objects (the extension list for `AFMT_OGG_VORBIS` is `"ogg\0oga\0"` and looks
correct in the source), rather than instrumenting the parser again.

Negative result: an explicit `.ogg`/`.oga`/`.opus` answer added at the end of
`probe_file_format()` (after the extension table loop) changed nothing on the
M6 — the library still reported `0 songs`, and `get_ogg_metadata()` was still
never entered. So the player rejects the file **before** the format probe, not
in it; the change was reverted rather than kept as dead code.

Everything below is ruled out for this defect: the metadata parser (never
entered), the extension table (bypassed on purpose, no change), the codec file
(`codecs/vorbis.codec` is deployed), the card image (the same directory indexes
an MP3), the database files (36-byte skeletons; the count comes from RAM).

## FIXED: every Ogg Vorbis and Opus file failed metadata (2026-12-07)

`get_ogg_metadata()` read the last 64 kB of the file into `id3->path`, which is
only `MAX_PATH` (260) bytes, and looped while `remaining < MAX_PATH`. After the
first window `MAX_PATH - remaining` became 0, `read()` returned 0, the loop
ended, and the header of the last Ogg page was usually still further back. So
`last_serial` stayed 0, the `serial != last_serial` check failed, and every Ogg
was dropped from the library — no decoder involvement at all.

The tail is now walked in `MAX_PATH`-sized windows with a 3-byte carry; only
the offset of the last `OggS` is kept, and 18 bytes are read from it.

Verified on the M6, candidate `dfa290ef…`:

* `/Music/t5-vorbis.ogg` — `library read finished: 1 songs`, `play 0` →
  `play 1 tracks from 0: /Music/t5-vorbis.ogg`, `track:`, PCM `RUNNING`,
  `hw_ptr` 155648;
* `/Music/t6-opus.opus` — `1 songs`, `play 1 tracks from 0: /Music/t6-opus.opus`,
  `track:`, PCM `RUNNING`.

`tests/run-all-host-tests.sh` stays green (rc=0, no SKIP).

Regression: `tests/run-ogg-library-test.sh` builds a 30 s Vorbis file (its last
page header sits far from the end), runs the simulator on it and requires the
database to end up non-empty (`usable=1 empty=0`), then kills only its own
player. It skips with exit 77 when no simulator build is present and is part
of `run-all-host-tests.sh`. RED was observed with the pre-fix simulator binary
(database stayed empty for the same fixture), GREEN with the fix.

### 2026-12-07 — physical audio: camera sweep inconclusive

With the headphones plugged in and a 554 Hz / 60 s FLAC playing (`PCM RUNNING`,
`hw_ptr` rising), neither DAC volume 15, 0 nor 255 produced a 554 Hz line in a
Brio 101 recording (2.1-2.8x noise, room peaks at 190-385 Hz). The ES9018
driver log shows `es9018_mute mute=0` and `SNDRV_PCM_TRIGGER_START`, and the
player sets `Master Playback Volume 15`, `CH1 Mixer En On`, both `Playback
* mute Off`, `DAC_AMP_POWER_TEST On`.

So the digital path is up and the analog result is unmeasured: the headphones
were not close enough to the camera for leakage, or the output is silent for a
reason this test cannot see. The comment "ES9018: 0 = loud, 255 = mute" in
audiohw-m6.c is therefore UNVERIFIED, not proven - a person with the unit in
their ears is needed for one A/B (15 vs 200 vs 0).

PHYSICAL_AUDIO_VERIFIED stays open; DEVICE_PLAYBACK_VERIFIED is unchanged.

### 2026-12-07 — no analog output even at full codec volume

Headphones confirmed plugged (`/sys/class/switch/h2w/state = 1`) and held
against the Brio microphone.  With `play 0` on the 60 s 554 Hz FLAC:

* PCM `RUNNING`, `hw_ptr` climbing (102400 -> 1904640);
* codec registers read back over debugfs: `0x0f`/`0x10` = `00 00` (max volume,
  0 = loud, 0xff = mute), so the DAC is not muted and not attenuated;
* driver log shows `es9018_mute mute=0` plus `SNDRV_PCM_TRIGGER_START`;
* 20 x `volup` (software volume) changed nothing;
* recordings at 15/100/200/0/255, both channels set, show room noise
  (peaks 190-365 Hz) but 554 Hz at 0.6-3.3x noise - no tone.

Trap found on the way: `tinymix "Master Playback Volume" 200 200` answers
`invalid value for index 1` and applies only the left channel, leaving the
right at `0xff` (mute).  The working syntax is `200,200`.  Every earlier
"volume sweep" that used two space-separated values was therefore half-muted.

State restored: `Master Playback Volume 15,15`, mixer levels 0, AP1/CP1 Off.

Conclusion: the digital path is proven up to the codec, and the codec reports
full volume with mute off, yet the analog output is silent.  This is now the
only open audio item and it is hardware/driver level, not ALSA routing.
Next diagnostic if it is picked up again: boot the stock Android side and
diff the same ES9018 register file while it plays, which shows what the
vendor driver sets that Rockbox does not.
