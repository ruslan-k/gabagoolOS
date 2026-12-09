# M6 test results

## 2026-12-09 — wire-level Wi-Fi gates, battery drain, and the release blocker fixes

### Wi-Fi release gates (artifact `72b200be`, USB unplugged, power save on)

- Packet loss: 3000 pings at 5/s to the gateway, 0 lost; min/avg/max
  1.31/21.6/1263 ms. The ~4 s stall pattern stays, so latency is documented as
  "acceptable for SSH and downloads, not for low-latency audio".
- Download: 100 MB over Wi-Fi in 17 s (46 Mbit/s), SHA-256 on the device matched
  the host copy byte for byte. Measured again at CPU max 676 MHz: 19 s, same
  file intact — the cap does not break streaming.
- Playback with Wi-Fi active: 30+ minutes of the long file, `stream error` 0,
  underruns recovered as usual.
- SSH: `sshd` listens on 0.0.0.0:2222, so LAN access works on 2222 while the
  adb forward stays on 22. Port 22 from the LAN is refused by design.

### Battery with USB unplugged

- Charging already stops at `Full`/`Trickle` (`chg_on=0`); with USB plugged the
  pack sits at 100% and ±7 mA, so drain cannot be measured while charging.
- Unplugged: 100% → 85% in 1.15 h, average -195 mA at 4.07 V, i.e. 13.0%/h with
  the screen at 70/255 and CPU capped at 676 MHz. That is roughly 7.5 h of
  playback on a full pack.
- Logger: `/data/battlog.csv`, one row per 30 s.

### Blockers closed

- Root partition was 86% full and a shadow deploy could not fit. Old copies
  (`m6-deploy/prod/new`, `stage`, `m6-rollback-30646`, `rockbox-voltest.m6`,
  synthetic images) were removed; the production rollback binary was kept at
  `/data/m6-rollback-stable.m6` (`fbc43810…`). Free space 42 → 81 MB.
- The shadow drill then exposed a real bug in `utils/m6-native/deploy/deploy.sh`:
  the doctor re-execs the script through `CALLER_CWD`, taken from a relative
  `$PWD`, so a relative invocation ran the wrong file (`deploy.sh: Permission
  denied`) and then reported `DEPLOY_JOURNAL_MISSING` because `stage_from` never
  ran in that process. `CALLER_CWD` is now pinned with `pwd -P`.
- M6-A1 is closed at the object level: `pcm-m6.o` has `openat` as its only
  guard-eligible undefined symbol and no `open`/`app_open`, so the Rockbox
  `open()` macro cannot rewrite `/dev/snd/pcmC0D0p`.

## 2026-12-09 — A-B NO-GO code disabled, and a second 48-minute soak on the same artifact

Artifact `72b200bee15bd4ced9609f0a317379583b79c5216062bb4925b1d48d40ed5e73`.

The merge tree still had the decoder-accurate A-B turn compiled in
(`AB_REPEAT_ENABLE` is needed by upstream sloppy 1.5 for `REPEAT_AB`), and
`playback.c` called `codec_ab_turn()` from `audio_codec_update_elapsed` — the
two P0s the review rejected. The call is now gone; `playback.o` has no
reference to `codec_ab_turn` (verified with `nm` and `objdump`), A-B loops on
playback's position checks, and the enum/UI stay compiled.

Soak on that artifact: one 2808 s file, no watcher. The UI reached 2909 s and
reported `stopped`; three underruns, each recovered with `streak=1`; `stream
error` count was 0; the player stayed alive (`pid 29277`). One earlier launch
was refused with `M6_SESSION_BUSY` because a previous candidate still held the
session; the run above is the one whose `/proc/<pid>/maps` showed
`/m6-newroot/.../rockbox-audiofix.m6` with the matching hash.

Wi-Fi on the same boot, playback running, USB SSH aside: `ping -c 300 -i 0.2`
to the gateway gave 0% loss, min/avg/max 1.5/27.5/1173.8 ms — no loss, but a
1.17 s tail, so the high-latency finding stands and its cause is still open.

Audibility was measured, not asserted: the host's USB capture device (Logitech
Brio 101, `plughw:2,0`) recorded through the same session, volume at maximum.
Playing gave mean -21.6 dB / peak -1.6 dB with 54.8% of the energy between
2 and 8 kHz; paused, the same room measured -40.4 dB / -29.2 dB and 23.6% in
that band. The signal follows the transport state, so the jack really carries
the track on `72b200be`.

## 2026-12-09 — release build and a 48-minute single-file soak

Artifact `07c39d38a0425cbd693cc1ec9c7598e5a6496f52c578411c922ae65982468591`
(built from `000bc4f`, no per-track PCM chatter). Owner confirmed audible music
on it before the soak.

Soak: one 2808 s file (`zz-soak45.mp3`, twelve concatenated plays of the test
track) started through the cmd channel, no watcher, no restarts. The UI reached
2903 s and reported `stopped`; the player stayed alive until the launcher
timeout. Seven underruns occurred and every one recovered
(`underrun rearm … streak=1`), `stream error` count was 0. The stalls behind them
are visible in the same log as `lag: … 402 ms pass`, i.e. UI work blocking the
writer longer than the 372 ms buffer, not a dead stream.

Host suite: `tests/run-all-host-tests.sh` passes locally with `EXIT=0` and no
SKIP once `libasan` is layered on the host (previously that one suite could only
run in the CI image). CI run `48307257427` is green on `5ee1d4d`; the docs-only
push after it is skipped by the new `paths-ignore`.

## 2026-12-07 — first device run of the candidate sandbox (`06b37a0`)

`DEVICE_VERIFIED` for the sandbox; the verdict check is not working yet.

Run: the candidate was a copy of the installed, trusted `rockbox.m6`, so the
sandbox was under test and not the player.

What the device proved:

- the sandbox builds its private `/dev`, chroots and execs;
- the player reached the panel: `M6_DISPLAY_READY 480x800 RGB565->RGBA ION=2`,
  `M6_GABAGOOL_DECON_PRESENT_ACCEPTED 480x800`, `M6_PRESENT frames=100`;
- audio opened: `M6 pcm: mmap ready rate=44100 period=4096`, `dma_start`,
  `START queued=12288`, then `source ended`;
- the library scan started: `tagcache: scanning '/Music'`;
- the card was read-only from inside the chroot: a probe got `EROFS` writing to
  `/data/mnt/sd_0`, while the same path statfs'd as `0x4d44` (vfat);
- the installed player was untouched: sha256
  `926a225d45b2dd12efc05d1b78eb241aed5e2ea8...` before and after;
- clean exit: no `rockbox` process left, load 0.11, ADB responsive, lock not
  held.

Two defects only the device could show, both fixed at `06b37a0`:

- `mount(ROOT,ROOT,MS_BIND)` without `MS_REC` shadows every submit, so the card
  and the scratch vanished and the player refused to start. A host test could
  not have caught this: it needs the mounts to exist.
- the supplicant control directory was fatal when absent, and Android has no
  `/run`, so no hosted session could start at all.

First verdict that matched reality, after one more fix (`fa9150a`):

```
exit=137 deadline=1 display_ready=1 frames=100 verdict=CANDIDATE_PASS
sha 926a225d45b2dd12efc05d1b78eb241aed5e2ea8...
```

Earlier records said `display_ready=0 frames=0`, and the log scan was not to
blame. The player never exits: it opened the PCM, drew and kept playing, so the
alarm fired, and the old handler called `_exit(4)` from the signal without
writing a record. The records that looked like failures were from earlier runs
that died at the card check. The deadline is now an end condition - the handler
records that it fired and kills the child - and a pass means the panel came up,
a frame went out, and the session ended either by exit 0 or by our own deadline.
A player that hangs before drawing still fails.

### Synthetic card (`fa9150a` + this commit)

`tests/make-synth-card.sh` builds a 32 MB vfat image with seven files of known
frequency, duration and rate (mp3 440 Hz, flac 554, wav 659, aac 880, vorbis
1046, opus 1318 at 48 kHz, alac 1760) and a `synth.tsv` of what each should be.
`--card=DIR` binds it instead of the user's card, under the same vfat check and
the same read-only remount, so a test session cannot even read their music.

On the device: `mount -o loop,ro` needed `/dev/loop*`, which Magisk does not
create (only `/dev/block/loop*`); symlinks into `/dev` (a tmpfs, so they vanish
on reboot) were enough. The session then ran with
`deadline=1 display_ready=1 frames=1300 verdict=CANDIDATE_PASS`, and the log
shows `thread: codec created`, `pcm: dma_start`, `pcm: START queued=12288` and
`pcm: source ended` - one track decoded and played to its end.


### Per-format playback: not verifiable this way (`547c9de` + this)

Seven single-format images exist and every session reaches the PCM. The next
question was whether the file is really played, and the answer is no - not in
this environment, and the earlier wording in this file ("played a source to its
end") was wrong.

`source ended` is not tied to the track at all. Files of 12, 16 and 20 seconds,
and a 200 KB block of random bytes named `.mp3`, all report it at about 3.6 s
(36, 36, 37, 49 tenths). The log shows why: `START queued=12288` is about 70 ms
of 44.1 kHz stereo, the buffer drains and the source reports its end. The
session drew frames and produced no audio stream.

Sending `toggle` through the command file does start a second stream
(`START queued` count goes to 2), but the second `source ended` then arrives at
36.4 s for the 12 s file and 36.6 s for the 32 s one - again a constant, not the
file's length. So neither the counters, the timing, nor the PCM rate separate
one format from another: every run resamples to 44100 and the rate field says
44100 for all of them.

Status: `NOT_TESTED` for playback and decoding, and the reason is recorded here
so the same three measurements are not repeated.

Two more hypotheses, both tested and both wrong:

- *The tagcache rebuild interrupts audio.* A second session reusing the first
  one's scratch (`--keep`, database already built, `tagcache: scanning` count 0
  against 2) still reports `source ended` at 3.6 s. Nothing to do with the scan.
- *`shot` gives a screen to drive the UI by.* No `screenshot saved` line appears
  at all, and no png lands in the scratch: the destination is the card, which
  is read-only here.

And the size tells the real story: `START queued` is 1024 bytes, about 6 ms of
44.1 kHz stereo, not the 12288 seen earlier. The audio engine is not running -
no track is decoded at all in this session - and `source ended` is simply the
token buffer draining. Every `M6 pcm:` line proves the PCM path was opened, and
nothing more.

So playback, decoding, per-format verification, the soak and the UI harness are
all behind one thing: the player will not start a stream without a real UI
action, and the sandbox cannot observe the UI it would have to act on.

One more probe, and it closes the line of enquiry rather than opening it. The
player child during a session (`M6_SANDBOX_CHILD`; a cmdline match finds the
launcher instead, which has the player path in its arguments):

```
t2-flac child=8199  maps=25 threads=4 VmRSS 10592 kB  codecs mapped: none
t1-mp3  child=8255  maps=25 threads=4 VmRSS 10432 kB  codecs mapped: none
```

A UI-only session, identical for two different formats, with no codec in memory
and no difference in RSS that a loaded codec would explain. (Weak on its own:
Rockbox reads a codec into a buffer rather than mapping it, so absence from
`maps` would not prove much - but nothing else grew either.)

The one thing that would have named the format is now in the port: `abs_tick()`
logs `track: <path>` on every change, from the UI thread, because
`audio_current_track()` takes `id3_mutex` and calling it from the PCM path would
invert the locks. Built into `m6-arm-active` (11,422,920 bytes, sha256
`ea41e37fcf78f501…`). In a session it logs **nothing**, and that is the finding:
`path` never leaves empty, so no track is ever loaded.

Taps do not help either. Eight real touch events down the left column of the
480x800 panel (y = 120..540, x = 240) through the same path a finger takes, and
no track appeared. The session is a browser with no selection, and nothing in the
command interface can make one.

Stop-condition, recorded so it is not re-litigated: **the sandbox is a UI
session.** Verifying playback, per-format decode, the soak and input latency
there is not a matter of more probing - it needs the simulator's host decoders,
or a tap-driven session that can see what it taps. Until one of those exists,
those statuses are `NOT_TESTED` and no amount of additional device work will
change that.
 What the device does prove is
the sandbox: panel, frames, codecs installed, card read-only, scratch-backed
database, no residue.

Also learned: `next` and `toggle` through the command file do work (the file is
read and truncated), but against a stopped player they only move the selection,
so driving a playthrough that way needs a state machine the player does not
expose - and one file per card, which was the fallback, turned out not to prove
playback either (see above).

## 2026-12-07 — candidate launcher and soak monitor, after review (`c2e977d`)

`HOST_VERIFIED`. No device run: the review that shaped this found P0 defects, so
per its own conclusion nothing is launched on the M6 until a second review.

Launcher (`utils/m6-hosted/m6_gaba_launch.c`), eight confirmed defects fixed:
the lock was taken in the child and read in the parent, so it was never released
and every record named the artifact `-`; the scratch was mounted over
`/usr/data/tmp` while `HOME` is `/usr/data`, so settings, caches and the library
database went to the user's directory; read-only depended on a flag; a bare
mkdir could not tell a dead owner from a live one; `sha256_file()`'s result was
ignored; exit 0 alone was a pass; and nothing stopped a candidate running beside
the installed player.

Second review round replaced the mkdir lock with `flock(2)` — the rename
protocol could be stolen by two launchers that both read a stale owner — and
closed a retained-log path, unanchored marker matching, a hash/exec gap, a
silent record-write failure, and an env override that moved the lock aside.

Soak monitor: the progress column held the sample counter. Progress now comes
from the kernel's PCM `tstamp` and the player's `M6_PRESENT` frame count, the
run is pinned to `boot_id` + `starttime` + `/proc/<pid>/exe`, only newly
appended bytes are scanned for faults, and rotation truncates through the same
inode so the writer's fd stays valid.

Tests: `tests/run-all-host-tests.sh` runs six suites plus the unittest tree.
`--lock-check` and `--verdict-check` drive the real `lock_take()` and
`candidate_verdict()`; `tests/run-soak-monitor-test.sh` drives advancing,
frozen, stale-XRUN, swapped-pid and no-PCM cases with a fake player.

A second review returned **NO-GO** for the first device run. Rechecked each
item; all but two held, and those were fixed at `746df32`:

- **the persistent root was writable.** Dropping capabilities removes
  `CAP_DAC_OVERRIDE`, but the player is still uid 0 and
  `/data/local/br/opt/gabagool/rockbox.m6` is `-rwxr-xr-x root root` — writing
  it is ordinary ownership, not a capability. Candidate mode now binds the root
  onto itself and remounts it read-only; the scratch, card, `/sys` and `/proc`
  are separate mounts.
- **the verdict log was inside the sandbox.** It lived in the scratch, which is
  chrooted to `/usr/data`, so the candidate could unlink it or replace it with
  a symlink or a FIFO before the supervisor re-read the path: a false pass, a
  follow out of the sandbox, or a supervisor blocked for ever. It now lives
  beside the record under `/data`, unreachable after chroot.
- nothing closed inherited descriptors before exec; no deadline (now
  `--timeout`, default 120 s, `SIGALRM` kills the child and exits 4);
  `--keep` accepted a symlink as the scratch; `sha256_file()` ignored
  `ferror()`.

Left open, with reasons:

- a hash taken before and after cannot see an artifact swapped and restored in
  between.
- a player that lied on stderr would pass. Only a screenshot can settle that,
  which is what the device run is for.

## 2026-12-07 — the device is measurable again (`76ac9ac`)

`DEVICE_VERIFIED` for device state; the lock itself is `HOST_VERIFIED` plus
checked live on the device.

| | before | after |
|---|---|---|
| load average (1 min) | 278 | 0.63 |
| procs_running | 39 | 2 |
| threads | 1246 | 184 |
| watchdog copies | 437 | 1 (PID 1178) |

The respawner was PID 2126, the `service.d` loop running since boot — not the
file. Renaming the file left it alive and respawning. Killing 2126 and its 332
children cleared the device in about three minutes without a reboot.

The repo now holds the watchdog itself with a lock taken before the poll loop.
On the device: holder PID 1178 owns the lock, a second copy exits 0 without
reaching the loop. `tests/run-adb-watchdog-lock-test.sh` drives the real file —
live holder refused, dead holder taken over — 8 checks.

`adb_watchdog.sh` is restored in `/data/adb/service.d/`; `init.svc.adbd` running
and 5555 listening, so ADB over network survives a reboot.

## 2026-12-07 — one runner, and skip is not a pass (`d0fcb3a`)

`HOST_VERIFIED`, Linux host.

`tests/run-art-suites.sh` runs all fourteen art/Ogg/FLAC/launcher/gate suites
and keeps three outcomes apart. Before this, the three suites that need ffmpeg
or the sanitizer runtime exited 0 when they skipped, so a host without ffmpeg
reported a clean pass for work that had not run. They exit 77 now; the runner
counts SKIP separately and exits 77 itself if anything was skipped.

Current host: 14 passed, 0 failed, 0 skipped.

## 2026-12-07 — stb_image on damaged headers (`d93b898`)

`HOST_VERIFIED`, Linux host, needs ffmpeg.

`sloppy_art.c` probes with `stbi_info_from_memory()` before allocating at three
sites (258, 294, 363). `run-stb-corrupt-test.sh` feeds it every truncation
length of a real JPEG and PNG plus all eight single-bit flips in each of the
first 64 bytes: 1774 probes under ASan and UBSan, no report.

Finding: twelve damaged JPEG headers report an absurd width — 524468x120 from
381 bytes. The `w*h <= 4000000` guard in `sloppy_art.c` rejects them, so no
allocation follows. `need_kb` is computed before the guard, so I checked the
arithmetic: the worst 16-bit case, 65535x65535, is 37 MB, inside int32.

Not covered: the guard itself is asserted by inspection here, not by running
`sloppy_art.c` (needs LVGL), and PNG truncation reached the parser but produced
no header stb accepted.

## 2026-12-07 — real FLAC with a real JPEG (`327fa58`)

`HOST_VERIFIED`, Linux host, needs ffmpeg.

`run-flac-picture-real-test.sh` generates a FLAC, attaches a 765-byte JPEG from
a 300x300 frame via ffmpeg's `attached_pic`, walks the metadata block headers
the way `metadata.c` does, and hands the PICTURE block to the real
`parse_flac_album_art()`.

Checks: the block is accepted, the type is JPEG, the declared image length
equals the bytes present after the start offset, and `FF D8` sits at that
offset.

RED: `*picframe_pos = pos - 3` -> `FAIL: block declares 0 image bytes, 768
present`. GREEN: `ok: 765 image bytes at 42, JPEG SOI`.

## 2026-12-07 — late thumbnail dropped (`a1e422a`)

`SOURCE_VERIFIED`; no test, no device run.

The review's other open point: `sc_attach()` appends its image without checking
what the box already holds, so a thumbnail finishing after the full-size picture
painted over it. `sc_poll()` now drops a finished job whose box already has an
image.

The test for this would be `art_scaled_test.c` (both completion orders, sync
fallback, failed decode, box deletion, slot exhaustion, under ASan and TSan,
which the review asked for). It cannot run here: it needs
`../build-support/compile-sloppy.log`, absent in this tree, and fails the same
way on unmodified HEAD. Rebuilding that dependency is the next task on the art
side.

## 2026-12-07 — continuation-flag check abandoned, with the reason

Attempted after review, then reverted; the tree is back at `f1ca2e8`.

The proposed check ("a page may only claim to continue an open packet") cannot
fire in this reader:

- `ogg_file_read()` reads a page header only inside
  `if (packet_remaining <= 0) { if (packet_ended) break; ... }`.
- While a packet spans pages, `packet_remaining > 0`, so no header is read and
  no flag can be inspected.
- Once a packet has ended, the reader breaks out, so the next page's flag is
  never reached either.

The fixture itself built and behaved (page A: flags 0x02, last lace 255; page B:
flags 0x01), but both the honest and the lying file produced the same 568 bytes,
because the second page is not read on that path at all.

Three attempts were spent here before the reason was found by reading the call
sequence rather than by trying more variants. Recorded so it is not retried.

## 2026-12-07 — Ogg page version (`fc70010`)

`HOST_VERIFIED`, Linux host.

`run-ogg-version-test.sh` builds two 63-byte pages that differ in one byte (the
structure version, offset 4) and drives the real `file_read_page_header()`:

- version 0 -> accepted
- version 1 -> refused

RED on the old code: both were accepted. GREEN now.

All other Ogg tests still pass: `run-vorbis-cross-page-test.sh`,
`run-ogg-picture-consumer-test.sh`, `run-base64-test.sh`,
`run-flac-picture-test.sh`.

M6 build: `rockbox.m6` `88aa0c49950b276f…`.

## 2026-12-07 — ASan/UBSan on the FLAC picture parser (`ac2f0b5`)

`HOST_VERIFIED`, Linux host.

`run-art-asan-test.sh` compiles `flac_picture_test.c` with
`-fsanitize=address,undefined` plus `san_link_dir()` (the runtime lives in
`/tmp/asanlib` because this host's `/usr` is read-only) and runs it with
`detect_leaks=1`.

Result: clean, no report. The test makes nine `parse_flac_album_art()` calls on
real fixtures, so it is not a green run over an empty case.

Attempted first and abandoned: wrapping the existing runner scripts with
`CC="gcc -fsanitize=..." LDFLAGS=...`. They build their own command lines and
never read `LDFLAGS`, so the link failed and the run proved nothing.

Not done: the same pass on the Ogg/Vorbis path, and on `sloppy_art.c`'s own
worker code (it needs LVGL stubs).

## 2026-12-07 — attach ordering (`23a0215`)

`SOURCE_VERIFIED`; no device run (M6 at load 212, P0-0).

Review of `0ae241c` found two faults, both confirmed by reading the code:

- `sl_art_apply_scaled_async()` returns "queued", but `album_big_cover()`
  deleted the note under the box immediately. A job that then failed left the
  box blank.
- a slow job let `album_big_poll()` draw the full-size picture without removing
  the thumbnail, so the two stacked.

Fixed where the picture lands: `sc_poll()` clears non-image children at attach,
and `album_big_poll()` deletes the thumbnail it replaces. `sc_poll()` is shared,
so every async caller gets the same guarantee.

Not covered: no test exercises the attach ordering — `art_scaled_test.c` would
be the place, and it cannot run here (needs `../build-support/compile-sloppy.log`).
That is the open gap for this change.

## 2026-12-07 — big cover off the UI thread (`0ae241c`)

`SOURCE_VERIFIED` on the device path, `HOST_VERIFIED` for the pieces that can
run here. No device measurement: the M6 is at load 238 (P0-0).

- `album_big_cover()` now calls `sl_art_apply_scaled_async()`. That function was
  already in use by the live tiles and tested by `art_scaled_test.c`; it falls
  back to `sl_art_apply_scaled()` when all slots are busy, so the old behaviour
  is the fallback.
- Host timing of the scale alone (`scale565`, 240->480 box filter): 1.72 ms.
  The card read of 96 KB is the larger cost and is what moved off the thread.
- `run-art-scaled-test.sh` cannot run here: it wants
  `../build-support/compile-sloppy.log`, which this tree does not have. It fails
  the same way on unmodified HEAD, so it is an infrastructure gap, not a
  regression.

M6 build: `rockbox.m6` `d8ba47ef1a0ec0d0…`.

## 2026-12-07 — picture worker reuse (`e952138`)

`HOST_VERIFIED`, Linux host (glibc), no device run.

`run-pic-reuse-test.sh` extracts the real `sl_pic_start()`/`sl_pic_poll()` from
`sloppy_art.c` and drives the "worker finished, never polled" path.

- Old code, 1500 unpolled starts: RSS 2732 -> 21164 kB, `Threads` stays 1.
- Fixed code, same run: RSS 2668 -> 2668 kB.
- The `Threads` count does not move either way: glibc reuses the slot, so the
  leak is invisible to a thread count and needs the RSS check. 40 iterations
  also showed nothing — the loop has to be long.
- Also verified: a 2x2 PNG (CRCs checked) decodes through the honest
  start/poll path, 3 times, returning 1 each time.

M6 build: `rockbox.m6` `ade72e73c5e5529f…`.

## 2026-12-07 — cover sizing (`f7c3183`)

`HOST_VERIFIED`, Linux host, no device run.

- `run-art-alloc-test.sh` takes `stb_fit565()` out of `sloppy_art.c` and drives
  it directly. Requests: 1x1 -> 2 B, 240x240 -> 115200 B, 4000x3000 -> 86400 B,
  30000x30000 -> 115200 B, 16666x240 -> 1440 B, 240x16666 -> 1440 B,
  4000x1 -> 480 B. All within `fit*fit*2`. A refused allocation returns NULL
  with the caller's `out_w`/`out_h` untouched. A 10x6 image is not upscaled.
- The 16666x240 case is the defect: before the fix it requested 7.6 MB, since
  only the short side was capped.
- M6 build: `rockbox.m6` `879ecd649d56d2f8…`. One pre-existing `stb_image.h`
  `-Wunused-function` warning, unrelated to this change.

## 2026-12-07 — host checkpoint at `4f8ae1b`

All green, Linux host, gcc/shell only, no device run:

- `utils/m6-native/tests` — 75 tests OK.
- `apps/sloppy/tests`: base64, flac-picture, flac-meta, vorbis-cross-page,
  library, ogg-picture-consumer — all pass.
- `tests/run-adb-watchdog-guard-test.sh` — the keep-alive guard counts 0/1/32
  watchdogs correctly by cmdline, ignores its own line, and a `ps` line naming
  only `/system/bin/sh` does not match (the trap that hid the leak).
- `tests/run-m6-gate-test.sh` — nine branches: admits a clean device; refuses
  changed boot_id, autostart not disabled, PCM busy, load 250, load 8.99,
  broken ps, unreadable fds, player already running.

M6 build unchanged since `708cd4a1…` (`vorbis.c` untouched by today's later work).

## 2026-12-07 — device unusable, so no device measurements

`BLOCKED_EXTERNAL`. The M6 is on ADB (`init.svc.bootanim=stopped`, boot_id
`c74cdeeb-…`, unchanged all session) but not usable for testing:

- load average 210-248, `/proc/stat` ~100 % system time with idle flat;
- 415 orphaned `/system/bin/sh` processes from a self-matching keep-alive guard
  (see BLOCKED_TASKS P0-0);
- `/proc` walks and `su`-forked commands take minutes; `m6-gaba-gate.sh` did not
  finish in 180 s.

No playback, UI, latency, memory or power numbers were taken on the device in
this state, and none are reported. Host tests are unaffected.

## 2026-12-07 — Ogg cover length and offset (`244827f`)

`HOST_VERIFIED`, Linux host, gcc, no device run.

- `apps/sloppy/tests/run-vorbis-cross-page-test.sh` — **passes**, with three RED
  checks that each fail the test when the corresponding part of the old code is
  put back:
  - RED 1 `len > file.packet_remaining`: zero tags (the pre-`9fb871a` guard).
  - RED 2 the page-local loop exit: `TITLE` read, `ARTIST` dropped.
  - RED 3 no picture-size check: a block claiming 32 bytes it does not carry is
    announced as a cover (`has_embedded_albumart == true`).
- The green run reads a real encoder's stream whose comment packet is spread
  over pages, with a real JPEG in a FLAC picture block. Cover announced at
  `albumart.pos 239`, `size 740`; decoding from that offset yields the JPEG
  signature (`ff d8 ff`) at +0. The fixture's cover is trimmed so its block
  starts two bytes into a base64 group, which is the mid-group case that the
  earlier `SOURCE_VERIFIED` P1-3 claim called a defect. It is not one for the
  shipped consumer; the end-to-end check is what proved that.
- A 48 KiB cover is announced (`albumart pos 279 size 64028`). An earlier
  attempt at this fix refused it, which the independent review caught and a
  direct run confirmed: the old code displayed it, the attempt did not. Not
  shipped.
- The same run with a file whose picture declares 32 bytes more than it has:
  no cover (`art 0`).
- `run-base64-test.sh`, `run-flac-picture-test.sh`, `run-flac-meta-test.sh`,
  `run-library-tests.sh`, `run-art-retry-test.sh` — all pass after the change.
- `run-ogg-picture-consumer-test.sh` — the consumer's own `stb_ogg_picture()`
  and `stb_b64*()`, extracted from `sloppy_art.c` at run time, decode the
  `(pos, size)` span for pictures starting at all three residues mod 3
  (38/39/40 bytes into the block, via picture descriptions of 0/1/2).  Each
  decodes to bytes identical to the JPEG on disk.
- A missing fixture now fails the suite instead of silently skipping its case.
- M6 target build (`fiiom6linux`, `m6-arm-active`): `rockbox.m6`
  `708cd4a143533bdf…`, `CC lib/rbcodec/metadata/vorbis.c` with no warning. Not
  installed on the device.

**Independent review (chatgpt-use), four rounds.** Round 1 caught a P1 the
first attempt introduced: refusing covers larger than `id3->path`, when
`sloppy_art.c` reads the picture from the file by offset and every ordinary
embedded cover would have been lost. Round 2 found the size had been re-quoted
in base64 letters while `stb_start()` reads physical bytes; round 3 found the
length still measured against the comment *including* the tag name, and that
the residue fixtures never varied the residue. All corrected. Final verdict:
approve for device testing, no P0/P1 left in the hunk. The reviewer did not
execute the tests.

Not covered: the device. `id3->path` is 1024 bytes on the M6 and 512 on the R1,
so the same code has a tighter cover limit there; nothing was run on either.

## 2026-12-06 current p28 readback and one-shot handoff (`d7ddd9d`)

- `VERIFIED` Read-only dump of mmcblk0p28: 5,242,880 bytes, SHA-256 `9d99f92273bd02e5a09c1748398dbc05889469a02e71860daa3d9d9e0f63123a`. Parsed uImage/gzip/newc has selector `/init` (28,112 bytes, SHA-256 `69b1991e99f150f91f68f4e9396585b5083af2059cb71ccb72f32438dd267ce0`), byte-identical to `/m6-init-selector` in Android. No partition writes.
- `VERIFIED` On disk: one-shot marker root:root 0644/17 bytes and ignored default marker root:root 0644/23 bytes. Source `m6-init-gabagool-default.c:123–135` requires 0600 at the second check. One-shot marker chmod 0600 and guard restore to saved 210 s script were read back before reboot. New Linux boot `6931fa88-6dd6-4a8e-b9f3-100bcb547fd0` accepted the flag and reached SSH via ADB forward; marker consumed, watchdog rebooted after ~180 s to Android boot `ad295bf3-116c-4b92-abed-8d6e41d63a60`, `sys.boot_completed=1`. Default marker remains 0644; one-shot flag absent after return.
- `BLOCKED` Gate under Linux logged `held: no matching committed triple` to uptime 183 s. `/data/m6-deploy/prod` absent; no player launched, so neither the new first-frame marker nor playback was tested on this run. No fake terminal state was written.
- `VERIFIED` Exact target BusyBox `grep -E '^[0-9a-f]{64}  rockbox.m6$'` matched a 64-digit probe (rc 0). This does **not** prove the gate's missing manifest or playback works.
- `VERIFIED` Full host suite after the checkpoint: **74/74 pass** in 46.254 s (`python3 -m unittest discover -s utils/m6-native/tests -p 'test_*.py'`); `sh -n` for boot guard and `git diff --check` also pass. A prior invocation was interrupted by its 180 s command timeout and is not evidence of failure. The pre-existing dirty `apps/sloppy/sloppy.c` was left untouched.
- `VERIFIED` (host sandbox, not physical device) chatgpt-use found that `supervise()` could accept an injected request in production despite CLI `accept` refusal. A sandbox test first failed with `DEPLOY_ACCEPTED`; after gating the watcher on `TOPMODE != prod`, the same test passed and the full suite passed **75/75** in 51.165 s; `sh -n` and `git diff --check` passed. Production deploy and player startup remain **BLOCKED**.
- `VERIFIED` (host sandbox only) `BootGuardTest` showed an empty `/run/m6-boot-accepted` falsely retained the default marker before the guard fix; exact-value-only guard passed after the fix, including corrupt content and both legitimate marker locations. Full suite **76/76** in 49.001 s; `sh -n` and `git diff --check` pass. The guard is **not device-installed**; no on-device acceptance claim.
- `VERIFIED` (host sandbox only) The guard now accepts only when the **current** `boot_id` matches `/.m6-gabagool-ready`, closing the stale-marker P1. New tests: current boot keeps default; old `/etc`+`/run` markers without a matching ready file and a previous-boot ready both disable it; empty/corrupt/missing ready disables it. Full suite **75/75** in 49.195 s; `sh -n`, `git diff --check` pass. Still **NOT_TESTED** on device; `rm`-failure handling unchanged.


Historical entries below describe the state **at the time of that test**; their "currently installed" labels are not the live state. See [PROGRESS.md](PROGRESS.md) for current hashes and GO/NO-GO.

## 2026-12-06 independent gate review and isolated M6 rerun (`0488295`)

- `FAILED` preimage `2a0e930`: chatgpt-use `m6-brain-gate-review-2a0e930-20261206` identified false permanent hold on normal gate sleep, unsynchronized single-file supervisor restore, and loss of `/run` transaction state after reboot. The previously stated LKG auto-update after 60 s was not implemented.
- `VERIFIED` candidate `0488295`: actual brain/gate scripts under an isolated test root passed 53/53 host tests (four new behavioral checks). Real `flock` contention for >10 gate retries, unfinished session for >10 retries, restoration to `RESTORED`, four genuine rapid supervisor/gate exits and a failed crash-budget write behaved as expected; no production triple files changed.
- `VERIFIED` physical M6 `/run/m6-gate-drill` copy: after SHA-matched script staging, path rewrites were checked to stay inside the drill directory. BusyBox yielded `DRILL_BUSY_HELD`, then `DRILL_UNFINISHED_HELD`, then `DRILL_RELEASED_AND_STARTED` with zero recorded crashes. The first trial was invalid because the test's lock fd was inherited by the background gate; it was corrected with `9>&-` before the successful trial. Device boot ID unchanged; no production process or file was touched. `sh -n` and `git diff --check` passed.
- `BLOCKED` production safety: installed `/etc` brain/gate hashes remain `ae8af513…`/`0f6a8f7f…` (not the fixed scripts); `/run/m6-session/prod` is tmpfs, and the deployer cannot take exclusive DEPLOY before requesting STOP while the gate owns shared DEPLOY. Neither production triple deployment nor reboot/poweroff is GO. Review of `0488295` is pending.

## 2026-12-06 boot stub, gate and inittab installed (b0f33f1)

- `VERIFIED` (device) topology corrected: the running handoff root is `/` on
  `/dev/mmcblk0p43` (live `/etc/inittab` has 10 lines; `::respawn:/etc/m6-brain.sh`);
  `/data/local/br` is a leftover bind of the blob strip and holds only an old
  inittab copy. `/m6-cache/compasos/root` exists but is not the live root. The
  earlier `df` data (290 MB root) that suggested near-full came from a different
  view; `du -skx /` on the live root is ~126 MB.
- `VERIFIED` (device) 1,298 stale `/.m6-gabagool-native-*.log` files from
  Dec 5 removed (5 MB); the two newest kept.
- `VERIFIED` (device) bootstrap installed atomically (stage → `sha256sum`
  check → `mv`, 512 KB free-space probe passed): `/etc/m6-brain.sh`
  `ae8af513…`, `/etc/m6-player-gate.sh` `0f6a8f7f…`, `/etc/inittab`
  `6dceb90c…`, plus `/etc/m6-gabagool.sh.lkg` `06ed6338…`. Backup of the
  previous supervisor and inittab in `/data/m6-bootstrap-backup-1796549538/`.
- `NOT_TESTED` the new boot path in a real boot: it only takes effect on the
  next boot, and a real power cycle is not yet authorised.
- `FAILED` (superseded): early sandbox checks exercised an old brain that restored only the supervisor from `.lkg` and incorrectly held on normal gate respawns. The review of `2a0e930` found both behaviors unsafe; see the new candidate/drill section above.

## 2026-12-06 deploy protocol v2 + space reclamation (7d3b8af)

- `VERIFIED` (host) 49/49 `unittest discover` pass, two consecutive runs, after
  the fail-closed protocol rewrite (global DEPLOY/EXEC locks, terminal states,
  hold-preserving failures, single production session dir).
- `VERIFIED` (device, temporary copy in `/run`) gate hold semantics: unfinished
  `INSTALLING`/`ARMED` session → gate alive but EXEC released (so `recover` can
  run); `RESTORED` → supervisor starts and a deployer cannot take DEPLOY or EXEC;
  after the player exits both locks are free.
- `VERIFIED` (device) shadow drill on the microSD still passes end to end
  (`DEPLOY_INSTALLED → DEPLOY_TIMEOUT → DEPLOY_RESTORED`), production triple
  unchanged (`cb0bb3c9…`, `e661581d…`, `06ed6338…`), player PID 15393.
- `VERIFIED` (device) space reclamation moved 5 player backups (57 MB) and two
  BT experiment dirs to `/run/m6-sd/m6-backups/2026-12-06/` with per-file digest
  readback; `/data/local/br/opt/gabagool` dropped from 78 MB to 11 MB. The live
  player digest was unchanged before and after. `df` is unusable for the root
  filesystem here (`df /m6-cache` errors, `/` reports empty), so free space must
  be judged by `du` and by real writes.
- `BLOCKED` initial production triple deployment: the bootstrap gate is installed, but its old logic must be replaced, persistent session state and a safe stop-before-lock protocol must be verified before invoking production `deploy.sh`.

## 2026-12-06 baseline (native prepared unit)

- `VERIFIED` read-only identity: USB serial `0000048df47627d4`, kernel `3.18.14-user-g70eb6b8-dirty`, native Linux and BusyBox PID 1; ADB transport works but `/system/bin/sh` is denied; SSH through verified USB forward tcp:32222→tcp:2222 works. Boot ID `bd67f010-4a1d-4811-a45d-2e9340135a83`, uptime >35,858 s at collection. No raw partition writes.
- `VERIFIED` installed player SHA-256 `cb0bb3c94d30909f83fa16fe89f19452382c8738c6b68915a9a5e96aa878e231`; root supervisor SHA-256 `06ed6338a2666d0be8eb815f4f664d710e467273ec4856b8a8d80e74ecbb1c1e`; launcher SHA-256 `e661581dd15cdae60ef015b47c32fb9f2fb4740ae5fbe5e60f7709719ee1af62`. These are device-installed preimages, not newly built candidates.
- `FAILED` requested shutdown: `sloppy.log` last line `power: off, the card let go`; launcher last line `M6_DISPLAY_CLOSED frames=1394 retired=1394 failed=0`; PID 27823 remained running ~4 h afterward, panel dark (`bl_power=4`), PCM `SETUP`, CPU 99.8% of one core over 12.15s. See [performance](PERFORMANCE.md) and [known issues](KNOWN_ISSUES.md).
- `VERIFIED` security boundary: PID 27823 UID 0, GID 1023, CapEff/CapBnd 0, PID namespace differs from global PID 1. The supervisor and launcher are root-owned; the SD is a vfat RW mount `/run/m6-sd` owned uid/gid 1023.
- `NOT_TESTED` today: fresh physical playback, shutdown/reboot after patch, cold start, Wi-Fi, BT, UI p50/p95/p99, current draw, leak stress and 24-hour playback. Previous owner-confirmed headphone MP3 playback (2026-12-05) is historical evidence only; it does not certify all formats/routes.

## 2026-12-06 P0 shutdown candidate (guarded hardware presentation; shutdown NOT_TESTED)

- Minimal M6-only code: `system-fiio-m6.c` exits 80/81 instead of invoking BusyBox power applets in the capless namespace; existing launcher propagates the exit code; root `m6-gabagool.sh` records a latch, syncs, checks ordinary SD unmount, preserves same-boot ready markers for the boot guards, and asks the global init to shut down/reboot. On cleanup/backend error it sleeps instead of re-entering BusyBox `::respawn`. No change to launcher, p28, kernel, bootloader, or user data.
- `VERIFIED` eight host tests of the **actual shell branch** using mocked `sync`, `umount`, `poweroff`, `reboot` and `sleep`: success 80/81, nonrequests 0/1/127/137/139/255, failed unmount and failed backend; latch blocks a simulated respawn; matching M6 `_exit` codes; exit 80/81 before or exactly at the first-frame timeout; and a real dummy child still alive at timeout is terminated/reaped before the supervisor can exit. Both timeout tests failed before their respective fixes and passed afterward. `sh -n` and `git diff --check` passed. Tests mock the privileged backend, not the device PMIC.
- `VERIFIED` clean isolated ARM32 musl build from `port-active` in `m6-arm-active` (not the dirty `port-pinned` tree); ELF 32-bit ARM EABI5 PIE; candidate SHA-256 `4d190872cf6eae5976a9d559974b6d32c42fb6ae49f72b0c70ae2864d1ccaa1f`, 11,418,824 bytes. Full build log: host-local `~/.hermes/cache/scratch/m6-build-active.log`; 141 warnings across the whole existing tree; compare warnings before calling any of them newly introduced. Incremental rebuild after the shell-only timeout fix returned 0 with the same binary SHA.
- Regression: M6 BT snapshot parser and generic BT/tick-stall tests passed in a pre-existing Ubuntu 22.04 container with working ASan/UBSan runtimes. Library test fails to compile (`strlcpy` undeclared in its fixture); tagcache USB fixture links with undefined `__threads` on this host; EQ test requires unavailable old revision `6e7387fb29`. These are test-harness limitations, not physical successes.

## 2026-12-06 guarded M6 deployment and verified automatic restore

- `VERIFIED` old player and supervisor had exact host-backed SHA-256 preimages. The one-use 120-second root watchdog was exercised in a host sandbox: it restored exact old player/supervisor from an unaccepted candidate and retained the candidate with the acceptance marker. On M6, an initial idle watchdog expired without modifying the old installation.
- `VERIFIED` candidate pair was copied to same-filesystem temporary paths, hashed, atomically renamed into `/data/local/br/opt/gabagool/rockbox.m6` and `/etc/m6-gabagool.sh`, synced, and read back via a fresh pinned SSH connection. Old PID 27823 (the ~100%-core shutdown spinner) was stopped by exact PID/start time; BusyBox respawn launched the candidate as PID 14967 on the same boot ID. Its own log recorded `GABA_NATIVE_SANDBOX_OK`, `M6_PRESENT frames=1`, `GABA_NATIVE_FIRST_FRAME`, `M6_PRESENT frames=200`, PCM DMA start/stop, and a Wi-Fi scan; its panel backlight sysfs read `bl_power=0`, brightness 91. This proves a software first frame, **not** visually inspected screen content or audio quality.
- `VERIFIED` the watchdog was deliberately **not accepted** without a trustworthy physical-screen check. At its deadline it logged `M6_AUTORESTORE` with the exact preimage hashes, stopped only the candidate, and BusyBox respawn launched the restored old player PID 15393 with its own first-frame log. Fresh SSH readback confirmed both original hashes and the unchanged boot ID. Deployment did not deliberately edit settings or music; the player did write its ordinary logs/cache. The USB camera frame was entirely black and cannot serve as visual evidence.
- `NOT_TESTED` the exit-80/81 handoff, root power backend, SD unmount, reboot/cold start, screen visibility, audible playback, and stability beyond the brief guarded run. **The currently installed pair is the old preimage, not the candidate.**
- `VERIFIED` read-only current boot: uptime >38,748 s (past both 180/210-second guards), both ready markers exist, host SD mountinfo reports `179:33` vfat on `/run/m6-sd`, and root `/run/m6-power-request` is absent. This does **not** establish safe early-boot failure handling or a post-poweroff recovery path.
- `VERIFIED` review of `c68d906` found launcher `PR_SET_PDEATHSIG` cleared by `setgid(1023)` (documented Linux behavior); review of `4f57586` found a lost wakeup in the first TERM-grace implementation; review of `e1ebfa5` flagged a PID-reuse window between child reap and clearing `child_pid`, plus signals before handler installation. The M6-only launcher candidate blocks TERM/INT/HUP across fork until the parent installs its handler, rearms PDEATHSIG after credential changes, confirms it with `PR_GET_PDEATHSIG` in self-test, uses a pipe parent-liveness handshake, and kills its exact child on termination. `waitid(WEXITED|WNOWAIT)` leaves the exited child's PID reserved until `child_pid` is cleared, then `waitpid` reaps it. ARM32 static launcher compiled with `-Wall -Wextra -Werror`; candidate SHA-256 `8a97fcb3d6128e26c4d285449e308be84aa9e3c8f950514a09f80a643364a847` matched temporary `/run` staging, and the real M6 `--self-test` passed: `pid=1 ppid=0 caps=0 no_new_privs=1 sys=ro proc=ro raw_devices=absent backlight=fds pdeath=SIGKILL`. Host C regression passed 10 consecutive runs: normal child exit 80/81, TERM-ignoring child killed/reaped (`rc=137`), and TERM while the parent waited on the handshake pipe. Eight shell shutdown tests also pass. Temporary staging was removed and read back absent; old installed launcher/player/supervisor hashes and player PID 15393 remained unchanged. **Real long-lived namespace child termination and production triple deployment are NOT_TESTED.**
- `VERIFIED` review of `ebd06f4` found two **conditional** P1 risks: inherited `SIGCHLD=SIG_IGN` could auto-reap and invalidate the reserved PID; an inherited blocked TERM would remain blocked when the parent restored its previous mask. The installed launcher showed `SigIgn=0x4` and `SigBlk=0` (so neither risk was observed in the current running process). The candidate now resets SIGCHLD to default before fork and explicitly unblocks TERM/INT/HUP in the parent; the child restores its original mask. A new host regression starts with SIGCHLD ignored and TERM blocked, exercises the production `prepare_signals`/`watch_child`/`wait_child`, and checks exit 80 plus the resulting mask. Ten host lifecycle runs and eight shell tests passed. New static ARM32 musl launcher SHA-256 `2651d55f0f1e636644f6969ffe91e867eaf647395e8fdb49b799890192075612` (`-Wall -Wextra -Werror`) matched after isolated `/run` staging on M6; real `--self-test` again confirmed PID 1, caps=0, `pdeath=SIGKILL`. Stage was removed and read back absent; installed old three-file hashes and player PID 15393 were unchanged. **Production deployment and long-lived namespace child cleanup are still NOT_TESTED.**
- `VERIFIED` physical M6 **isolated test-only** lifecycle: an ARM32 musl probe built from production `prepare_signals`/`watch_child`/`wait_child` spawned a capability-dropped PID-namespace init with `getpid()==1`, `getppid()==0`, `pdeath=SIGKILL` and SIGTERM ignored. It accessed no player, PCM or framebuffer. Initial probe runs SHA `0c171adb...` (TERM) and `c419b6f...` (parent death) completed, but the independent review of `e75aee8` found a **P0 in that test harness**: delayed `kill(getppid(),SIGTERM)` could target PID 1 if its parent died first; the extra sender also held the READY pipe. That version must not be rerun. No evidence it hit this failure in the completed runs.
- `VERIFIED` intermediate shell-driver rerun on M6 (probe SHA `376f68f8...`, no internal signal sender) gave TERM: parent=24599, child=24601, `rc=137`, child absent; SIGKILL: parent=24613, child=24616, shell `wait` 137, child absent. Review of `cd42d18` then found **P0 issues in the shell driver**: BusyBox may reap a background job early (PID reuse before `kill`), and its cleanup `kill` is TOCTOU against `/proc` start-time checks. **That shell driver must not be rerun**; it was removed from the repository.
- `VERIFIED` earlier C driver revision on M6 (driver SHA `70cfc34...`, probe SHA `376f68f8...`): `--device` TERM-only to probe PID 25481 produced probe `M6_PROBE_PASS ... rc=137` (namespace child 25482); `--parent-kill` SIGKILL of probe PID with child 25500 removed namespace PID 1 in 62 ms.
- `VERIFIED` final C driver + probe on physical M6 after review-driven hardening. Driver `--selfcheck` passes host and on device (resets inherited `SIGCHLD` ignore, rejects mismatched READY lines, exact `waitpid`). Device runs, driver SHA `4b1d016845ef8e66e5ec6e9004fb7a54372422065b0d613588a54768f50b86f0`, probe SHA `376f68f8...`: `--device` → `M6_DRIVER_PASS mode=--device parent=exit=0 child=26500`; `--parent-kill` → `M6_DRIVER_PASS mode=--parent-kill parent=SIGKILL child=26507`. The driver owns the probe as its unreaped child and signals only that PID, never a namespaced child; the probe keeps its own SIGALRM bounds. Staged binaries read back absent, both probe children gone from `/proc`, and installed launcher/supervisor/player hashes, boot ID and player PID 15393 unchanged. This supports the **lifecycle mechanism**, not production player shutdown, UI, audio or the power backend.

## 2026-12-06 smoke-only power interlock

- `VERIFIED` (host only) review of `3a93df4` flagged a **P0 for any guarded smoke deployment**: supervisor exit 80/81 armed the real SD `umount` + `/sbin/poweroff|reboot` pair, so a software smoke run could power the device off with no verified way to turn it back on. `utils/m6-native/m6-gabagool.sh` now honours `/run/m6-smoke-request`: a present latch at startup ends in `GABA_NATIVE_SMOKE_LATCHED` + hold (no mount, no player), and exit 80/81 with the latch logs `GABA_NATIVE_SMOKE_POWER_REFUSED` and holds **before** any `sync`, `umount` or power backend. `test_shutdown.py` grows to 10 tests, including a mutation test that deletes the runtime guard and asserts the run then reaches `umount` (proving the test can fail). `sh -n` and `git diff --check` pass. **Not deployed to M6; the installed old supervisor has none of this.**

## 2026-12-06 deploy: shadow drill verified on the device

- `VERIFIED` (device, boot id `bd67f010-4a1d-4811-a45d-2e9340135a83`) the
  transaction engine ran on real M6 hardware and storage in shadow mode:
  `M6_DEPLOY_SHADOW=/data/m6-deploy-shadow ... start 10 rollback-only` printed
  `DEPLOY_INSTALLED -> DEPLOY_TIMEOUT -> DEPLOY_RESTORED`; all three shadow
  targets returned to their original digests and `deploy-stop` was cleared.
- `VERIFIED` (device) the three production files were untouched by the drill
  and kept `cb0bb3c9…` (player), `e661581d…` (launcher), `06ed6338…`
  (supervisor); boot id and uptime continuity show no reboot occurred.
- `VERIFIED` (host) 38/38 `unittest discover` tests pass, three consecutive
  runs, including shadow isolation, rollback-only refusal in production,
  journaled swaps and `recover` after an interrupted install.
- `NOT_TESTED` production install: still blocked pending the player gate
  (quiescence) and `/data`-resident session (reboot recovery).

## 2026-12-06 deploy transaction rewrite after review

- `VERIFIED` (host sandbox) `utils/m6-native/deploy/deploy.sh` rewritten as a single-owner transaction: `ARMED -> ACTIVE -> RESTORING -> RESTORED`, `ACTIVE -> ACCEPTED`. Fixes the three P0s from the review of `3f4ae39`: the stop marker is now one constant read by both the supervisor (`/run/m6-deploy-stop`) and the deployer; `pidof` signalling is gone (launcher is matched by its own `/proc/*/cmdline`); the watchdog no longer triggers a rollback before staging, because `arm` runs while the originals are still in place and `ACTIVE` is only entered once the candidate digests appear.
- `VERIFIED` (host sandbox) rollback stages a verified copy of all three files next to their targets, verifies every back-up hash first, swaps with `mv -f`, re-checks the original digests, then clears the stop marker and `/run/m6-power-request` together. `accept` requires `ACTIVE`, a commit id echoed into the accept flag, and a live digest match.
- `VERIFIED` (host sandbox) `test_deploy.py` covers timeout restore, no-restore-while-armed, accept-keeps, accept twice, accept-before-active, tamper-while-ACTIVE, explicit restore, corrupt backup, duplicate manifest, and the supervisor sharing the stop marker — **25/25 tests pass** in `python3 -m unittest discover -s utils/m6-native/tests -p 'test_*.py'`.
- `NOT_TESTED` on M6: the transaction has never run on the device and no candidate triple is installed. Installed files remain the originals (`cb0bb3c9...`, `e661581d...`, `06ed6338...`).


- `VERIFIED` (host only) review of `58f542a` found a **P0 in the activation order**: setting the smoke flag after the first frame leaves a window where a player exit 80/81 reaches the real `umount`/power backend. The supervisor now arms `/run/m6-smoke-request` **before** launching the player (`GABA_NATIVE_SMOKE_ARMED`, abort on failure), and a separate persistent `/.m6-gabagool-smoke-hold` blocks respawn while the runtime flag only blocks power. Tests: 11 shutdown tests including a launch-order test and the runtime mutation test.
- `VERIFIED` (host sandbox only) new `utils/m6-native/deploy/deploy.sh` implements the triple-file watchdog: it identifies files by SHA-256 (never by PID), and on mismatch, timeout or `restore` rewrites the original bytes and modes through same-directory temp files plus `rename(2)`, confirming the original hashes afterwards. `test_deploy.py` covers timeout restore, accept keeps candidates, tamper-triggered immediate restore, explicit restore, bad manifest refusal, and status reporting — 6 tests. Combined suite: **17/17 pass**. Player `4d190872...` rebuilt unchanged; launcher `2651d55f...`.
- `VERIFIED` (device, read-only) busybox feature check before trusting the deploy script: `date +%s` works, `chown root:root` works as root, `/proc/<pid>/cmdline` is readable, `sha256sum`/`tr`/`grep` present, shell `read` splits fields. **`stat` is absent on M6**, so the restore path no longer calls `stat -c %a`: it copies bytes with `cat`, applies `${M6_DEPLOY_MODE-0755}`, restores timestamps with `touch -r`, and uses `mv -f`. Suite re-run after the change: 17/17.
- `NOT_TESTED` on M6: the deploy script has never run on the device, and no candidate triple is installed. **Installed files remain the originals** (`cb0bb3c9...`, `e661581d...`, `06ed6338...`).


- chatgpt-use reviewed remote commits `e4e41756`, `fd8c6c2`, `ec69f97`, `c68d906`, `4f57586`, `e1ebfa5`, `ebd06f4`, `1d1f136` (launcher source review PASS), `e75aee8`, `cd42d18`, `8f153b3`, `3a93df4` and `58f542a` (CHANGES_REQUIRED: smoke activation order). The activation order is fixed locally and a triple-file deploy watchdog now exists; both await independent review. Early-boot failure, visual screen verification and physical power recovery remain open. See [progress](PROGRESS.md).
- `VERIFIED` (host only) Guard rework after review: acceptance comes only from `/.m6-gabagool-ready` naming the current `boot_id`; an unremovable default parks (selector parity) instead of rebooting. 3 guard tests + full suite **75/75** in 52.364 s. The first version of this change was broken (`&&` assignment, `/dev/console` redirect order) and was caught by the tests before commit; no device install, no on-device claim.
- `VERIFIED` (compile + source check) `sloppy_art.c` now builds the off-UI thumb finder and card root on any non-simulator hosted target; before, the M6 compiled the stub and ran every thumb check on the UI thread. Guard checker: fails on old source (13 lines under the `HIBY_R1` guard), passes on the new one; `arm-buildroot-linux-musleabihf-gcc -c` with `-DAPPLICATION -DFIIO_M6_LINUX` OK; full `make` in `m6-arm-active` → `rockbox.m6` `7b1e7ca7…` (11,418,824 B, previous `fbc43810…`), no new warning from this file. Not on device. chatgpt-use review: PASS, with `CHANGES_REQUIRED` on the comment's overclaim (corrected) and a new P1 (transient failures cached as permanent `.miss`).
- `VERIFIED` (host test + compile) Art miss policy: `apps/sloppy/tests/art_retry_test.c` fails on the previous "always cache the miss" policy (4 failures) and passes on the new one (out of memory, too big for RAM, unreadable source, thumbnails unwritable are all retried; a real "no art" is still cached). Full `make` with the M6 toolchain links `rockbox.m6` `c24ae7e5…` with no new warning from `sloppy_art.c`. Not on device; on-device behaviour is unproven.
- `VERIFIED` (compile) Linked `rockbox.m6` `a30fd906…` with the find thread's attribute destroyed only at join time; no new warnings. Behaviour on device unproven.
- `VERIFIED` (host test + compile) Bounded art wait: the no-thread path waits at most 40 x 50 ms and lets a stuck decode finish in a later collect. The earlier `art_wait_test.c` was retired because it re-implemented the state machine instead of exercising `art_collect()`; the 2 s cap is a source constant, not a device measurement.
- `VERIFIED` (host test + compile) Tag-parser bounds: `flac_picture_test.c` (compiled against the real `parse_flac_album_art()` via the generated `flac_picture.inc`) — old parser: 4 failures (truncated block mis-parsed, unknown type not reset, absurd MIME length accepted, padding ignored); new parser: passes, plus the well-formed jpeg/png/gif cases. `base64_decode()` bounds check is no longer simulator-only. Full `make` → `rockbox.m6` `3e2abfde…`, no new warnings; 75/75 host tests. Not on device.
- `VERIFIED` (host test) `base64_decode()`: "TWFu"→"Man", "TQ=="→"M", two groups back to back, bytes below '+' and above 'z' decoded as nothing (old code returned garbage/`FAIL` for both), garbage after valid data stops at the garbage. Old decoder: 2 failures, new: `ok`.
- `VERIFIED` (host test + compile) FLAC block walk (`flac_meta_test.c`, real `get_flac_metadata()` from a generated fragment): broken PICTURE → track parses, no art; STREAMINFO of 10 bytes → `false`; valid cover larger than the read buffer → track parses, no art (documented limit, not a regression from the old code which would have stored an offset past the block). Old code crashed the host build on the first oversized-MIME case, so the test is known to discriminate. Full `make` → `rockbox.m6` `381b327b…`, no new warnings.

## The seven formats, played in the simulator

HOST_VERIFIED, not DEVICE_VERIFIED. The simulator (docs/m6/SIMULATOR.md) runs
the production app, serves the production remote API on 127.0.0.1:4400, and
plays a card of synthetic files. `tests/sim-playback-check.sh` plays each and
watches the reported position:

```
wav 2740/3000  flac 2739/3000  mp3 2743/3030  aac 2739/3023
ogg 2660/3000  opus 2993/3006  alac 2693/3000        all PLAYED
```

Each is a 3 s 440 Hz sine, so a decoder that produced noise or silence would
still advance the position - this proves the decoder runs and the stream
reaches the output, not that the samples are right. Comparing the samples is
the next step and needs an output capture, not a position.

The device is unchanged: the same files there still cannot be started from the
sandbox, which never loads a track at all.

## 15-minute monitored run in the simulator

`tests/sim-soak.sh 15` - headless, detached player, the card queued, a sample
every 5 s of position, length, RSS, threads and CPU:

```
verdict=PASS reason=OK elapsed=900s playing=750s rss_peak=26332kB
181 samples; threads 5 throughout; no stall, no restart, no growth
```

HOST_VERIFIED. The 150 s that were not playing are the gaps between queue
rounds, not dropouts: a sample taken just after a track ends sees
`playing:false` before the next begins. What this does not prove is that the
audio was continuous or correct - only that the player never stalled while it
said it was playing, and that nothing grew.
## Candidate artefact identity, checked on the device

`/data/m6-candidate-session.log` after a session whose candidate was built from
`97abfb2`:

```
c4978ff15360f25015163570c75fed9d1ff0d2d75e58daf6d6c7b24632823065 player=opt/gabagool/rockbox.m6.candidate ...
```

and `sha256sum` of that build on the host is
`c4978ff15360f25015163570c75fed9d1ff0d2d75e58daf6d6c7b24632823065`. Same bytes,
so the supervisor records the artefact it actually ran, not a neighbour.

That matters because an earlier record carried `926a225d...` - the *production*
player's hash - under the same `player=...candidate` name. That was not a
launcher defect: the file at that path was then a copy of the production binary,
because the pushes into the root-owned directory had not landed. The hash told
the truth about the bytes even when the name did not.

DEVICE_VERIFIED.
## Transport controls, through the player's own remote (host)

Driven over `/api/*` against the simulator, token in
`<root>/.gabagoolos-m6/sloppy/remote-phones`:

```
play:   playing=true pos=2140
pause:  playing=false, pos 2420 -> 2420 (frozen for 2 s)
volume: 100 -> 99 -> 100   (c=down, c=up)
next:   t-wav -> t-flac    (queue of all seven files)
prev:   t-flac -> t-wav
```

HOST_VERIFIED for play, pause, volume down/up, next and prev.

Two corrections that cost a round each and are worth writing down: the verbs are
`up`/`down` for volume (`voldown` is the name in the port's cmd file, not in the
API), and `next`/`prev` need a queue - `/api/play?t=N` builds a one-track list,
so skipping past it leaves nothing playing and the title reads "Unknown song".

NOT tested this way: seek, shuffle, repeat, gapless, resume. The synthetic files
are three seconds long, which is shorter than a reliable measurement window.
## Seek, on a thirty-second file

The three-second synthetic files are shorter than any seek test needs, so two
thirty-second files were generated with `ffmpeg` (`t-long-flac.flac`,
`t-long-mp3.mp3`, 440 and 660 Hz). The tagcache did not see them until its
database was removed and the player rescanned - "database: no changes" hides a
new file, which is its own small trap.

```
play t=7 (t-long-flac):  pos=1393
seek?ms=20000:           pos=21362
seek?ms=2000:            pos=3366
```

HOST_VERIFIED for seek. The parameter is `ms` (`/api/seek?ms=`), not `p` - and
`/api/vol?v=` for volume, though `c=up`/`c=down` work too.

Note on the numbers: the position advances about 0.72 s per second of wall clock
in this headless run, so it is not a realtime reference - a seek is proven by the
jump, not by the rate.

### Shuffle and repeat, same instrument

```
shuffle: false -> true -> false -> true     (c=shuffle, read from /api/now)
repeat:  0 -> 1 -> 2 -> 0                   (c=repeat; 1 = all, 2 = one)
```

HOST_VERIFIED. `/api/now` reports both (`"shuffle":true,"repeat":2`), so the
state is read back rather than assumed from the tap.

Still NOT tested: gapless and resume. Gapless needs two files whose boundary is
seamless and an audio capture to prove there is no gap - the player's own `pos`
cannot show a 30 ms silence. Resume needs a real restart of the player, which in
the simulator means a fresh process and the same card.
## The transport checks have an instrument now

`tests/api-transport-check.sh` starts a headless player of its own, drives the
transport over `/api/*`, reads every result back from `/api/now`, and kills only
the process it started. Thirteen checks: play, pause, resume, volume down/up,
next, prev, shuffle both ways, repeat both ways, seek. Last run:

```
ok  play starts (true)              ok  volume down (100 -> 99)
ok  pause freezes the position      ok  volume up returns (100)
ok  pause reports stopped (false)   ok  next changes the track (t-flac -> t-mp3)
ok  resume moves the position       ok  prev comes back (t-flac)
ok  seek jumps (pos 21362)          ok  all transport checks pass
```

Two traps it now encodes, each of which cost a failed run first:

- **The player must start from its build tree.** Codecs are opened as
  `lib/rbcodec/codecs/<name>.codec`, relative to the working directory. Started
  from anywhere else, FLAC dies with `os_lc_open(...) failed` and playback stops
  after `Q_AUDIO_CODEC_COMPLETE: -1` - which reads like a decode bug and is a
  missing path. The earlier "it plays fine" runs were done from `sim-build`.
- **A cold start swallows the first play.** The script retries until
  `playing:true` instead of trusting a fixed sleep.

Raw measurements are kept beside it: `tests/data/soak-15min-20261207.csv` is the
fifteen-minute soak, one sample every five seconds, 183 lines.
## Three verdicts, and a session that cannot borrow another's frames

Found while checking the launcher on the M6 itself, after the deadline change.

**A missing artefact was silently succeeding.** `su -c "...; echo rc=$?"` expanded
`$?` in the device shell before `su` ran, so the first measurement read 0 for a
launcher that had actually refused. With the quoting fixed, a missing candidate is
`expected Gabagool binary: No such file or directory`, rc=1, and **no record line
at all** - which is right: nothing ran, so nothing is recorded.

**But on the way there, a real defect showed.** When the child died before it
created its session log, the supervisor scanned the previous session's log and
credited 300 frames and a ready panel to a run that never happened. The log is now
unlinked in the supervisor before the fork. Device evidence, both cases:

```
candidate absent:   rc=1, record lines: 0
candidate present:  M6_CANDIDATE STARTUP exit=137 deadline=1 display_ready=1 frames=100
                    rc=4
                    record: <hash> player=...candidate exit=137 deadline=1
                            display_ready=1 frames=100 verdict=CANDIDATE_STARTUP
```

The hash in the record is the deployed artifact's own, checked first by
`deploy-candidate.sh` (`c4978ff1...`, DEVICE_VERIFIED).

DEVICE_VERIFIED for: a deadline run is startup evidence (exit 4, `STARTUP`), a
clean exit after drawing is `CANDIDATE_PASS` (exit 0), a missing artifact neither
passes nor writes a verdict, and a new session cannot inherit frames.

Not claimed: that a `STARTUP` session played anything. Frames are the panel, not
the PCM. Playback proof needs the soak path, which reads audio progress.
## Screenshots reach the scratch, and a tap moves the UI - on the device

The player wrote screenshots to `<card>/Screenshots`, and a sandboxed session has
the card read-only, so every shot died with `EROFS`. The card is now only the
preferred place: `shot_real()` asks `access(card, W_OK)` once and falls back to
`$HOME` when the card is not writable. Inside a candidate session `HOME` is the
session scratch, so the same `/Screenshots` name lands where the test data lives.
Production, where the card is writable, keeps writing to the card.

On the M6, driven only through the command file and the player's own screenshot
path (no framebuffer reads):

```
printf 'tap 123 261' > /data/m6-candidate-data/rb/sloppy/cmd
printf 'shot'        > /data/m6-candidate-data/rb/sloppy/cmd
```

the player's log says

```
cmd: tap 123 261
action 12 (pages 1)
doing a page: Playlists
screenshot saved: /Screenshots/gabagoolOS 2026-12-07 at 15.19.01.png
```

and the file is at `/data/m6-candidate-data/Screenshots/` (6 069 bytes), pulled
and read: header "Playlists", back arrow, an honest empty state ("No saved
playlists found. Rockbox playlists in the Playlists folder will appear here."),
the "Spotify playlists" row, and the status bar at volume 66, 15:19, battery 100%.

DEVICE_VERIFIED for: screenshot to scratch, command file acknowledgement (the
file is emptied after the command runs), and a tap that navigates to a named page.

Simulator unchanged: its card is writable, so the same build still writes to
`simdisk/Screenshots` (new shot at 15:20:09).

The command channel is still the plain file: one command per poll, no ids, no
result code. It is test-only because the file lives in the session scratch, which
only a candidate session mounts.
## FLAC plays on the M6, through the port's own playback path

The command file grew one verb, `play <index>`, which calls the same
`play_list(&t,1,0,false)` the remote's `/api/play` uses. Not a tap on a list row:
the real playback start.

Session: candidate `00476c84...` (DEVICE_VERIFIED by `deploy-candidate.sh`), card
the synthetic `t2-flac.img` mounted read-only, `--timeout=300`.

```
cmd: play 0
play 1 tracks from 0: /Music/t2-flac.flac
now playing open
track: /Music/t2-flac.flac
playing on the jack
play: sound within 631 ms of a list started
```

ALSA, two reads four seconds apart:

```
state: RUNNING          state: RUNNING
hw_ptr : 462848         hw_ptr : 643072   appl_ptr: 655360
```

180 224 frames in about four seconds - 44.1 kHz stereo, as the file says. The
screenshot of the same moment reads "t2-flac", "Unknown Artist", `0:14 / 0:16`,
"FLAC 16/44.1 kHz · 1/1", with the pause glyph up.

End of the one-track list:

```
track: -
doing back from Now Playing; stopped
ALSA: state SETUP
```

DEVICE_PLAYBACK_VERIFIED for FLAC: codec named by the player, position advanced
past 80%, PCM frames advanced at the file's rate, and the queue ended as it
should with the page closing.

Not covered by this run: the other six formats on the device, XRUN counting,
damaged-file negative control, and whether a human hears the right thing
(PHYSICAL_AUDIO_VERIFIED stays with the user).

### 2026-12-07 — command channel still drives playback after the 128-byte buffer

M6, candidate `d62e4b0b…`, card with an MP3 beside an Ogg:

* `play 0` → `play 1 tracks from 0: /Music/t-mp3.mp3`;
* `shot` → `Screenshots/gabagoolOS 2026-12-07 at 16.14.54.png`, 29219 bytes;
* the picture shows Now Playing with **t-mp3**, `MP3 33 kbps · 1/1`, `0:01 / 0:03`
  and the pause glyph (playing).

DEVICE_VERIFIED for the command channel itself (`play`, `shot`); the Ogg beside
the MP3 in the same folder is still absent from the library (see
KNOWN_ISSUES).

### 2026-12-07 — all seven formats: indexed and started on the M6

Candidate `dfa290ef…` (Ogg tail fix), card `synth.img` with one file per format:

* `library read finished: 7 songs, 1 albums` (was 5 before the fix);
* `play 0…6` each produced `play 1 tracks from 0: <the expected file>` and a
  matching `track:` line: `t1-mp3.mp3`, `t2-flac.flac`, `t3-wav.wav`,
  `t4-aac.m4a`, `t5-vorbis.ogg`, `t6-opus.opus`, `t7-alac.m4a`;
* PCM `RUNNING` with advancing `hw_ptr` was measured separately for FLAC
  (`462848→643072`), Ogg (`155648`) and Opus.

DEVICE_PLAYBACK_VERIFIED for track identity + start for all seven. Still open:
per-track PCM/XRUN sweep and the physical (audible) confirmation, which needs
the headphones plugged into the player (BLOCKED_EXTERNAL).

### 2026-12-07 — per-track PCM sweep, all seven formats (candidate)

Same card as the identity run, 2 s per track, `state` and `hw_ptr` read from
`/proc/asound/card0/pcm0p/sub0/status` (data in
`tests/data/pcm-sweep-20261207.csv`):

| track | state | hw_ptr |
|---|---|---|
| MP3 | RUNNING→RUNNING | 12288→102400 |
| FLAC | RUNNING→RUNNING | 151552→245760 |
| WAV | RUNNING→RUNNING | 294912→389120 |
| AAC | RUNNING→RUNNING | 438272→532480 |
| Vorbis | RUNNING→RUNNING | 581632→671744 |
| Opus | RUNNING→RUNNING | 12288→106496 |
| ALAC | RUNNING→RUNNING | 16384→110592 |

Every track advanced ~90 k frames in 2 s (~45 k/s at 44.1 kHz), state never
left RUNNING, and the log had zero `xrun`/`underrun`/decoder-error lines.
DEVICE_PLAYBACK_VERIFIED (frames + state + identity) for all seven; physical
audibility still needs the jack plugged in.

### 2026-12-07 — damaged-file negative control (candidate dfa290ef)

Card with one good MP3 (5 s) and one truncated copy of it (2000 bytes, header
intact, frames cut off):

* the library indexes both (`2 songs`) — an MP3 with a valid first frame is a
  track even when the body is missing, which is the honest outcome;
* `play 0` → `/Music/good.mp3`, plays;
* `play 1` → `/Music/bad.mp3` starts, then `track: -` 1.2 s later: the decoder
  runs out of data and the player ends the track;
* no crash, no hang, the session process exits on its own.

### 2026-12-07 — Ogg tail page is validated, not assumed (candidate 0f8ab033)

`get_ogg_metadata()` used to remember the newest `OggS` in the 64 kB tail and
believe it. Audio payload and trailing tags can contain those bytes, so the
offset is now validated: complete 27-byte header, `stream_structure_version 0`,
a non-empty segment table that fits the read, and — first choice — a page that
ends exactly at EOF. If nothing ends at EOF (trailing ID3v1-style tag), the
newest structurally valid page is used instead. Reads retry on `EINTR`, offsets
are `off_t`, and the window size comes from `sizeof(id3->path)`.

Device, card with the same 5 s Vorbis twice — one copy with 128 trailing tag
bytes, one with 128 junk bytes that start with `OggS`:

* `library read finished: 2 songs` — both files indexed;
* `play 0` -> `/Music/trailing.ogg`, `play 1` -> `/Music/junk.ogg`, PCM
  `hw_ptr 241664` and rising.

Host regression `tests/run-ogg-library-test.sh` now builds both fixtures and
requires `usable=1 empty=0` plus both names in the metadata log (the flags alone
do not count files). Simulator rebuilt with the new parser: ok. `run-all-host-tests.sh`: rc=0, no SKIP.

### 2026-12-07 — Ogg page validation, round two (candidate b38a7bc5)

Second review round found four real holes; the file now:

* validates each `OggS` hit where it is found instead of keeping 64 offsets,
  so a payload full of fake headers cannot evict the real page;
* scans up to 1 MB of tail (was 64 kB) so a file followed by a tag block keeps
  its last page inside the window;
* allows nsegs=0? No: a zero-segment page is legal Ogg but carries no granule,
  and accepting it let a tag block starting with `OggS` beat the real page;
* reads exactly 27 bytes with a retry loop for short reads and `EINTR`;
* rejects a granule that does not fit 32 bits or is the -1 marker, and refuses
  a file whose sample rate is zero instead of dividing by it;
* restores the file offset before each window read — the nested validation
  seeks had silently displaced it, which made every Ogg fail.

Device, `/data/local/tmp/tail` (5 s Vorbis + trailing tag; + 128 junk bytes
starting with `OggS`): `library read finished: 2 songs`, both play, PCM
`hw_ptr 241664`. Seven-track card: `7 songs`, `play 4` -> `t5-vorbis.ogg`.

Host regression now builds four fixtures (long Ogg, trailing junk page,
300 fake headers, zero sample rate) and requires all three good ones read with
`usable=1 empty=0`; the zero-rate file must not crash the scan. Simulator
rebuilt in the podman image; `run-all-host-tests.sh`: rc=0, no SKIP.

Not done from the review (explicit, see the comment in ogg.c): the Ogg CRC is
not verified — a false page would also have to end exactly at EOF — and the
64-bit granule above 32 bits is refused rather than used.

### 2026-12-07 — transport verbs on the test channel (candidate f37b004a)

`m6_cmd_poll` grew `stop`, `pause`, `resume`, `seek <ms>` and `status`. The
status line is written to the player log, so a test reads the decoder state
instead of scraping pixels:

    status: flags=3 track=/Music/t7-alac.m4a pos=1021 len=5000

Measured on the M6, seven-track card:

* `play 6`, then `pause` -> `flags=3` (PLAY|PAUSE), `pos=1021` frozen;
* `resume` -> `flags=1`, position advanced to 1857 ms;
* `seek 1000` on a live track -> `pos=1000`; `seek 999999` is clamped to
  `length-250` instead of ending the track;
* `stop` -> `flags=0`, no track;
* `next`/`prev` keep their upstream behaviour: `play <index>` builds a
  one-track queue, so a skip ends that queue rather than switching tracks.

### 2026-12-07 — command file loses nothing; device transport regression

`m6_cmd_poll` truncated the command file after every read, so a command the
host wrote while the player was between `pread` and `ftruncate` was destroyed
(observed as a status line that never appeared). It now reads through a
persistent offset, executes one complete line per pass, and empties the file
only after every byte was acted on.

`tests/run-device-transport-test.sh` starts the candidate, waits out the
library scan, then drives `play`, `pause`, `resume`, `seek 1000`, `stop` and a
five-command burst, asserting the last status line after each step. A pipe
inside `su -c` is eaten by the outer shell, so log parsing stays on the host.

Passed on the M6 with a 60 s FLAC card: `burst: 4 -> 9, 5 sent`,
`transport-test: ok`. Host suite and simulator rebuild: rc=0.

### 2026-12-07 — R1 updater is absent from the M6 build

`apps/SOURCES` already routes `FIIO_M6_LINUX && !SIMULATOR` to the
`sloppy_ota_m6.c` stub (install false, upload 403, status NOKIE), while the
simulator keeps the R1 updater.  Verified on the artifacts themselves:

* `m6-arm-active/rockbox.m6`: 0 hits for `rockbox.r1`, `PLAN %s`,
  `.rockbox/update/`;
* `sim-build/rockboxui`: 1 / 1 / 16 hits, as expected for the R1 path.

`tests/run-ota-guard-test.sh` now asserts both halves and is part of
`run-all-host-tests.sh`; it fails if the M6 source routing ever picks the R1
updater back up or if the ARM artifact grows any R1 OTA marker.

### 2026-12-07 - soak monitor: atomic lock, real CLK_TCK, thermal/battery aborts

`soak-monitor.sh` now claims its single-instance lock with `mkdir` (two
monitors started together cannot both win), computes CPU from utime+stime
over the measured elapsed time with the kernel's CLK_TCK (getconf is absent on
the M6, so 100 is the verified fallback: a busy loop for 6 s moved 601 ticks),
treats `hw_ptr` as the progress signal ahead of tstamp and frames, leaves
missing frames telemetry empty instead of 0, and aborts on battery <= 10 %,
battery >= 45 C or SoC >= 75 C.

Two Android shell facts this depended on, both measured on the device:

* `${12}` is `$1` followed by a literal `2` - positional parameters past nine
  need `shift`;
* `tail -1` and `head -1` are silently wrong in toybox (they print the whole
  input and exit 0); only `tail -n 1` / `head -n 1` work.

Tests: `run-soak-monitor-test.sh` gained thermal and battery abort cases and a
second-monitor case; all pass. Device smoke with a fake player and a fake PCM
node wrote header + 4 clean rows, frames and hw_ptr populated, CPU 0 % for a
sleeping player.

### 2026-12-07 - original release year (upstream 1.5)

Ported the first G4 hunk: `original_year` in `struct mp3entry`, ID3 TDOR /
TORY / TOR frames and the `originalyear` / `originaldate` user text, MP4
`originaldate`/`year`, and the tagcache tag `tag_origyear`.  The tag database
magic moved to `0x54434811`, which makes an existing database rebuild itself
once; no migration is attempted, and nothing touches the user's card during
tests.

`apps/sloppy/tests/run-meta-origyear-test.sh` calls the real `parse_tag` and
checks: a date gives its year, the first tag wins over a later one, the name is
case-insensitive, junk gives 0.  It is in `run-all-host-tests.sh`.  ARM and
simulator both build with the new field.

### 2026-12-07 - original release year verified on the device

New test-only verb `meta <path>` logs the tags of one file through the same
reader the library scan uses.  With `t1-mp3.mp3` rewritten to carry a v2.4
TDOR of 1991-05-02 and put on the synthetic card, the candidate on the M6
logged:

```
meta: title=OrigYear Test year=0 origyear=1991 artist=M6
```

That is the first end-to-end confirmation of a G4 change on hardware
(DEVICE_VERIFIED for the parser; the tagcache column itself is exercised by the
same `get_metadata` result and the schema bump).

Two operational notes from the same run: the launcher refuses to start unless
a FAT32 card is mounted at `/data/mnt/sd_0`, and inside the sandbox the card
root is `/`, so `meta` takes a card-relative path (`/Music/tdor.mp3`), not a
host path.

### 2026-12-07 - playback starts at half a second (upstream 1.5)

`apps/pcmbuf.c`: with `HAVE_SLOPPY_UI`, playback now starts at `DATA_LEVEL(2)`
instead of the full watermark, as upstream 1.5 does.  The other half of that
pair - the interface yielding to the decoder whenever `pcmbuf_is_lowdata()` -
was already in our `sloppy.c`, so the change did not land alone.

Device, candidate `99f2ec8` (sha1), FLAC 44.1/16 on the synthetic long card:

- 60 s of playback, still "playing on the jack" at the end, `0` matches for
  XRUN / underrun / panic / fault in the log;
- the player's own line `play: sound within 631 ms of a list started` on the
  first play of a session; three stop/play cycles logged 0.29 s, 0.63 s and
  0.88 s from `cmd: play` to `track:`, i.e. it is not a clean distribution and
  no before/after difference is claimed.

Deferred from the same upstream hunk: the album-shuffle crossfade exception,
which needs `sloppy_shuffle_albums` (G8) before it can exist.

### 2026-12-07 - a corrupt track stops cleanly

Candidate `99f2ec8` on the bad card (`junk.ogg`, `trailing.ogg`): `play 0`
started `trailing.ogg`; `play 1` started `junk.ogg`, which logged
`track: -` about 3.5 s later while the process stayed alive. So a decode
failure stops playback and returns to the stopped state - no hang, no crash,
no runaway process. The upstream 1.5 "recovery after a repeatedly failing
track" item therefore has nothing to fix in this observed case; it is marked
NOT_A_DEFECT, not ported blind.

## 2026-12-07 - a clean power-off is not a candidate failure

The one-hour idle soak ended at 6.5 minutes because the player powered itself
off after the default ten idle minutes: `sloppy.log` shows
`system event a0000000` then `power: off, the card let go`, the child exited
80, and the launcher recorded `exit=80 ... verdict=CANDIDATE_FAIL`. Exit 80 is
`_exit(80)` in `system-fiio-m6.c` - the player asking the supervisor to power
the unit off, by design.

`candidate_verdict()` now returns a third outcome for exit 80, recorded as
`CANDIDATE_POWEROFF` and treated as a finished run, not a failure. A power-off
with no frame drawn is still nothing. Evidence: `--verdict-check` on the host
and on the built ARM launcher (`sha256
d8c79cdebea0dc7fd547983aafde150eb1192d6f0a6f62af522f9673c7ff1ca8`,
`M6_VERDICT_CHECK_OK`), host suite pass, and the soak was restarted with
`idle poweroff: 0`. That setting lives on the card - `/.gabagoolos-m6` is a
symlink to it (`ROCKBOX_DIR` is `/.gabagoolos-m6`) - not in the player's data
directory, and the first attempt put it in the wrong place and powered off
again at 600 s exactly as before.

## 2026-12-07 - the metadata dispatcher is instrumented at last

`apps/sloppy/tests/instrument-metadata.sh` reported `39 ok, 1 failed` and had
done so for as long as the script existed: `lib/rbcodec/metadata/metadata.c`
used `errno` in a diagnostic without including `<errno.h>`. The Rockbox build
got away with it through include order; the standalone sanitizer compile did
not, so the one file that dispatches every parser was the one file ASan never
saw. Fixed with the include: `40 ok, 0 failed`. The ARM rebuild is byte
identical to the artifact on the device (`f4c94e38...`), so this changes no
code, only what the tests can see.

## 2026-12-07 - the metadata fuzz harness runs for the first time

`apps/sloppy/tests/run-meta-fuzz.sh` could not run as documented:

- `[ -n "$KEEP_WORK" ]` under `set -u` aborted the script whenever KEEP_WORK
  was unset, so the only documented invocation was the failing one.
- `tag_table.h` was never put in the build directory, so `make -j8` stopped at
  `tools/database/database.o` before compiling anything under test.
- After those two, the link failed with nine `undefined reference to sl_log`:
  the port's diagnostic calls in `metadata.c` and `tagcache.c` have no
  definition in the database tool or the fuzzer. `metadata.c` now defines a
  no-op under `__PCTOOL__`; the player keeps its own in `sloppy.c`.

Evidence inside `localhost/m6-gabagool-fuzz:22.04` (buildroot image plus
ffmpeg; the host cannot link ASan because its runtime `libasan.so.8` is not in
the live root): 15 seeds x 50 mutants = 750 damaged files, `rc=0`, no
`runtime error` or AddressSanitizer line. 200 mutants per seed also pass. The
ARM rebuild is still byte identical (`f4c94e38...`).

## 2026-12-07 - the CI was red, and had been all along

The workflow had never been looked at after it was pushed; `gh run list` shows
every run since the first one failing. The first real CI run found three
things the local suite could not:

- `m6-gaba-gate.sh` compared the load average with `$((10#$whole$frac))`.
  Ubuntu's `/bin/sh` is dash, which has no `base#` arithmetic: every gate case
  came back `rc=2`, `arithmetic expression: expecting EOF: "10#000"`. Rewritten
  with `sed 's/^0*//'`, which both shells accept.
- `run-ogg-picture-consumer-test.sh` read `/tmp/vorbis-cross.ogg` and told the
  reader another test made it. On a clean runner that file does not exist, so
  the pair only passed on a machine where something had left it behind. Both
  now call `make-vorbis-fixtures.sh`, which builds what is missing and returns
  77 - a skip - when the machine cannot encode Vorbis.
- `run-all-host-tests.sh` exits 77 when any suite is skipped, by design. The
  workflow treated 77 as a failure, so a clean runner could never be green.
  The step now turns 77 into a warning and says why.

After the fixes: `success`, 1m35s, run 47863720381 on `58646eb`, with
`host tests pass, 3 suite(s) skipped`.

## 2026-12-07 - a config file in the sandbox changes nothing

Two idle runs ended at 600 s with `system event a0000000` (BUTTON_POWER) and
`power: off, the card let go`, whatever `config.cfg` said. Trying to make the
soak longer found the reason:

- settings live in `/.gabagoolos-m6`, which in a candidate session is a bind
  of `<scratch>/rb` over the card's directory, and the card itself is
  remounted read-only;
- a `config.cfg` placed there is either hidden by that bind or ignored: with
  `backlight timeout: 5` the panel still dimmed at 45.7 s, the default;
- a save would have left `config.cfg.lastgood` behind; there is none, so no
  save happens either.

The `tap 240,400` idea did not work either: the tap landed at 600 s, and the
player powered off at 600.29 s anyway, so an injected tap is not what the idle
timer counts.

The real cause is in the launcher, not in `settings.c`: a candidate session
starts with `rm_rf(scratch)` unless `--keep` is passed (`m6_launch.c:508`), so
a `config.cfg` placed there beforehand is deleted before the player ever reads
it. `--keep` exists for exactly this. A soak that needs a setting seeds the
scratch and passes `--keep`; the earlier "settings do not load" reading was
wrong and is corrected here.

## 2026-12-07 - the command file is a test channel, not an interface

`m6_cmd_poll()` read `<data>/sloppy/cmd` in every build, production included.
The verbs are harmless (`play`, `seek`, `tap`, `shot`, `meta`), but a file on
a card the user can put in a card reader should not be able to drive the
player at all - it is a test channel and the goal says so.

Now the launcher sets `M6_CANDIDATE=1` for a candidate session, `M6_CMD=1`
marks a debug run, and anything else ignores the file. Same artifact, one
`getenv` at the top of the poll.

## 2026-12-08 - the first gate was not a gate (chatgpt-use review)

The first cut of the command-channel gate checked `getenv(...) != NULL`, and
chatgpt-use rejected it: the launcher never cleared the variables it did not
set, so a production launch that inherited `M6_CANDIDATE` or `M6_CMD` - or an
empty one, or `0` - would have enabled the channel; and a failed `setenv` in a
candidate session would have left the tests silently without a channel.

Applied as asked: the launcher `unsetenv`s both marks and, in a candidate
session, fails the launch if it cannot set `M6_CANDIDATE=1`; the player
accepts only the exact value `1`. Positive device check is in the soak
section; the production-path negative check stays open until a production
install gate exists, and it is written down as such rather than assumed.

## 2026-12-08 - one hour of idle, and the monitor that called it a failure

Run: candidate `f4c94e38...`, `--keep` with `idle poweroff: 0` seeded, synthetic
FAT card, no playback, unit on USB at 100 %. Started 1796661291, last sample
1796664909: 119 samples at 30 s = 59.5 minutes, ended by the monitor, not by
the player - `power: off` never appeared in the log.

- RSS 10 124 kB and VmHWM 10 760 kB, flat from the first sample to the last
- threads 4, fds 15, unchanged
- CPU 11 % of one core, unchanged while the panel was dark
- SoC 25 C, battery 4193-4194 mV (charging, so the current reading is useless)
- no XRUN lines, PCM closed throughout

The monitor ended with `ABORT PCM never running (state 'closed') for 3600 s`.
That is the monitor being wrong, not the run: an idle soak has no PCM to
advance. `SOAK_MODE=idle` now skips the progress rule and keeps every fault and
thermal/battery abort; `SOAK_MODE=playback` (the default) still aborts on a
closed or frozen PCM. Both are covered in `run-soak-monitor-test.sh`, including
the same closed-PCM file under both modes.

## 2026-12-08 - the channel gate, on the device

Launcher `l6` sha1 `9186527b...`, player `b7db37f0...` (11 427 036 bytes).

- Started with `M6_CMD=1` exported in the launching shell. The player's own
  `/proc/<pid>/environ` afterwards holds `M6_CANDIDATE=1` and no `M6_CMD` - the
  launcher clears what it did not set, as the review asked.
- `status` written to the command file ran: `status: flags=0 track= pos=0
  len=0`, then `cmd: status`, and the file went back to 0 bytes.
- The negative case - the production path - is not tested here: a production
  launch is `--player=opt/gabagool/rockbox.m6`, and pretending to be production
  would mean touching the installed binary. It stays open until a production
  install gate exists, instead of being argued from the candidate run.

## 2026-12-08 - the binary replacement has a tool, and a fake device to prove it

`utils/m6-native/m6-update.sh`: one binary, one tree, dry run by default; it
refuses a wrong model/board, a wrong sha256, a missing target, too little free
space, and a flat battery that is not charging. Install order is push -> verify
sha1 -> back up -> verify the backup's sha1 -> rename -> read the sha1 back;
a read-back that matches neither the old nor the new binary restores the backup
and fails.

Host: `tests/run-m6-update-test.sh` drives it against a fake `adb` with a fake
device tree (15 checks: dry run, bad sha, wrong model, missing target, flat
battery, charging override, happy path, backup bytes and backup sha1). It is in
`run-all-host-tests.sh`, so CI runs it.

Device: candidate tree, `alpha.2 -> alpha.1 -> alpha.2`, each step read-back
verified, backups `rockbox.m6.candidate.bak-1796668378` (alpha.2 bytes) and
`.bak-1796668398` (alpha.1 bytes) left in place. The production path was not
touched - the tool takes `--root`, and pretending to be production is not a
test.

## 2026-12-08 - the update tool after review: state it cannot prove is not a state it guesses

chatgpt-use's review of the first version found real holes, and each is closed
with a test rather than a sentence:

- unreadable `df` or battery was a warning (`say "warning: ..."`) and the write
  went ahead; now both are fail-closed.
- a root or target carrying a quote, a space, a glob or `..` went into a root
  shell; now `--root` must be under `/data` and both paths are character-checked
  before anything runs.
- the pushed file was verified, but the *staged* copy in the tree was not; now
  the staged copy's sha1 is checked before the rename, and the staging name is
  unique per run.
- the read-back could be unreadable and the old code would "restore" blind;
  now an unreadable read-back is `RECOVERY_REQUIRED` (nothing is touched), and
  the restore path itself is atomic: stage, verify the staged sha1, `sync`,
  rename, `sync`, verify.
- `mv` over a running binary is safe because the inode is what runs; `cp -p`
  keeps the mode, checked by a test that a 755 binary stays 755.
- one snapshot file is hashed (sha256) and pushed, and its sha1 is what the
  device verifies, so the identity checked is the identity installed.

Host: 29 checks in `tests/run-m6-update-test.sh`, including a poisoned read-back
that must restore the old binary and leave no staging or temp behind.
Device: `alpha.2 -> alpha.1 -> alpha.2`, each step `INSTALLED` with a verified
read-back; `alpha.2` again reports `ALREADY_INSTALLED` and writes nothing.

## 2026-12-08 - the launcher's ownership rule, found by using the tool on the device

After `m6-update.sh` replaced the candidate, the launcher refused to start it:
`expected Gabagool binary`. The check is not about the bytes - it is
`lstat` on the player, requiring `st_uid == 0` and no group or world write
bits. A file pushed by adb belongs to the `shell` user, `cp -p` kept that
owner, and the install looked fine by sha1 while being unusable by the very
program that runs it.

Fix: the tool now does `chown 0:0` and `chmod 755` on the staged file, checks
`stat -c %u:%a` equals `0:755` before the rename, removes the staging on any
failure, and warns after the rename if the installed file is not `0:755`.
Host tests cover the failing-`chown` branch (33 checks).

Lesson recorded where it belongs: a sha1 read-back proves the bytes, not that
the file can be executed by the loader that owns the rules.

## 2026-12-08 - playback still works with the coin gate

Same candidate build that carries the dark gate: synthetic card on loop5,
`play 0` over the test channel, three status reads two seconds apart -

```
[24.82] cmd: play 0
[26.78] status: flags=1 track=/Music/t1-mp3.mp3 pos=1699 len=5041 loops=2928 wait=3 dark=0
[28.80] status: flags=1 track=/Music/t1-mp3.mp3 pos=3762 len=5041 loops=3088 wait=3 dark=0
[30.82] status: flags=0 track= pos=0 len=0
```

Position advances, the track ends on its own, and the screen-on path (where the
coin warm-up still runs) is unaffected.

## 2026-12-08 - next and previous, on a queue that has somewhere to go

`play <index>` built a one-track queue, so `next` and `prev` had nothing to
move to and the first attempt proved only that a one-track list stays put. The
test channel now takes `play <index> <count>`, clamped to what the library has
and logged - `cmd: play 5 from 0 of 8` - so the queue is a fact, not an
assumption.

Transcript on the synthetic card (8 tracks), one command every 2 s:

```
cmd: play 5 from 0 of 8
status: flags=1 track=/Music/t1-mp3.mp3   pos=1699 len=5041
cmd: next
status: flags=1 track=/Music/t2-flac.flac pos=1625 len=5000
cmd: next
status: flags=1 track=/Music/t3-wav.wav   pos=1820 len=5000
cmd: prev            (elapsed ~3.8 s)
cmd: prev            (1 s later)
status: flags=1 track=/Music/t2-flac.flac pos=1718 len=5000
```

So: `next` walks the queue; `prev` past 3 s returns to the start of the
current track (the documented behaviour, and the code says so at the call
site); `prev` again inside 3 s goes to the previous track.

## 2026-12-08 - the digital path carries a real tone

`status` now reports `pcm=<peak>` and `age=<ms>`, and `dump` writes the last
4096 bytes handed to the ALSA ring. On the synthetic card, all three of
MP3/FLAC/WAV at volume 66-69 showed `pcm` in the 290-400 range at a live
`age`, so the writer is not feeding zeros.

The dump, analysed on the host: 1024 frames, peak 205, RMS 144.6, DC -2.4,
zero crossings giving 667 Hz for a 659 Hz file, identical channels. A real,
correctly-decoded tone reaches ALSA. Whatever silences the analog output is
downstream of that ring.

## 2026-12-08 - the camera microphone is not an instrument here

Attempted the obvious objective check: record the player's output with the USB
camera's microphone (Brio 101, the only capture source on the bench machine)
while a 659 Hz tone plays for 20 s.

Result: no tone. One-second windows across a 55 s recording, tone from 23 s to
43 s:

```
t=22s rms=1056.9  659Hz energy 603729
t=24s rms=1003.4  659Hz energy 1063509
t=30s rms= 973.2  659Hz energy   64264
t=40s rms= 983.0  659Hz energy   50128
t=44s rms= 963.3  659Hz energy  171797
```

RMS is flat (+-3 %) across the whole file; the 659 Hz energy wanders by 20x with
no relation to the tone window. The microphone is recording room noise and
nothing else.

A control test says the same thing from the other side: playing the same tone on
the bench machine itself produced no spike either (peak 1322, flat RMS), because
that machine's only audio sink is HDMI with no speakers - so the control proved
nothing about the microphone, and the microphone has never been shown to hear
anything at all in this arrangement.

Consequence: earlier "no tone in the recording" results are **not evidence** of
analog silence. They are evidence that this capture path hears nothing. The
question of whether the M6's analog output works stays open until a listener
or a working recorder is available.

## 2026-12-08 - the digital chain is a faithful copy, and the DAC volume convention is measured

Three things that were assumptions are now measurements.

1. **The ring carries the source, not a quiet version of it.** The synthetic
   track is 60 s of 1760 Hz; decoding it on the host gives peak 2896, RMS
   2047.5. Dumping the ring on the device at 3 s and at 20 s of the same
   playback gives peak 2896, RMS 2041 and 2052. Same bytes, twenty seconds
   apart, so the writer is neither starving nor drifting.

2. **The DMA really consumes.** `hw_ptr` sampled once a second for 20 s:
   28672, 77824, 126976, ... 966656 - about 49 000 frames a second, with
   `appl_ptr` staying one period ahead. State `RUNNING` throughout.

3. **DAC volume: 0 is loud, 255 is mute** - the driver's comment, measured. With
   the camera microphone at fixed gain and the same tone: hw volume 0 gave a
   1760 Hz component 30x its neighbours, hw volume 255 gave x0.6, hw 128 gave
   x4.7. So the register is attenuation, not gain.

The old "no sound" conclusion had a mundane cause as well: a player started by
the test harness was still alive (PID 1888, `libc.so ./opt/gabagool/
rockbox.m6.candidate`) and held `pcmC0D0p`. That is a harness artefact, not a
launcher defect - the real launcher uses `flock` on its session lock.

## 2026-12-08 - G2 core: built, not yet seen on the device

`sl_bad_track_watch()` (apps/sloppy/sloppy.c, called from `periodic`) counts
tracks that move on before 3 s of themselves played; three in a row stop
playback and write `audio: N tracks failed at the start, stopping`.

Status: SOURCE_VERIFIED + build (sha1 1a143b781b0d, 11 427 036 B) + host tests
pass. Device test NOT done: the harness kept loading a library from another
card - `database_*.tcd` in the candidate root survived the card swap, and the
run scanned `/Music/t7-alac.m4a`, `tdor.mp3` while the loop held the synthetic
card. Force a rescan (remove `$rb/database_*.tcd` and `$rb/sloppy/library.bin`)
before claiming a card is the one being played.

## 2026-12-08 - the R1 updater is shut on M6, and the door is tested

`apps/SOURCES` routes `FIIO_M6_LINUX` to `sloppy_ota_m6.c`, a stub: `boot`,
`scan`, `install`, `swap`, `upload_write`, `upload_end`, `check_online` and
`download` all refuse, and `sl_ota_status()` reports `SL_OTA_E_NOKEY`. The R1
updater is not compiled into the M6 build at all.

`tests/run-ota-guard-test.sh` proves both halves: the source routing (the M6
block selects the stub and not `sloppy_ota.c`) and the artifact (no
`.rockbox/rockbox.r1` string in the 11 427 036-byte binary). `rc=0` today.
Status: HOST_VERIFIED + ARTIFACT_VERIFIED.

## 2026-12-08 - why music was silent while the volume slider said 19: the ring says it

Dumped the ring at three volume levels during playback of the synthetic card
(peak of 4096 bytes of 16-bit stereo, full scale 32768):

| slider | ring peak | dBFS |
|--------|-----------|------|
| 100 %  | 2813      | -21.3 |
| 54 %   | 58        | -55.0 |
| 19 %   | 3         | -80.8 |
| 0 %    | 1         | silent |

So the level steps are about 0.85 dB each over roughly 85 dB, and everything
below half the slider is under -40 dB. That is the "player is silent but the
UI clicks are audible" report: at 19 % the music was 80 dB down.

Change: `volume_from_pct()`/`volume_pct()` now travel the top 45 % of the
range (0 dB at 100 %, about -38 dB at 0 %), so a slider at half way is a
listenable level instead of -40 dB. Measured after: 100 % still gives full
scale (peak 2910, -21.0 dBFS, the file's own level). The level step itself is
untouched - key presses still move one Rockbox step.

## 2026-12-08 - settings survive a restart, and the volume change does too

Two runs of the candidate in a row: first reported `vol=99`, then 30 `voldown`
commands, `vol=59`; killed the process, started a fresh one - `vol=59` again.
So the settings file is read back on the next start in the candidate root.
Status: DEVICE_VERIFIED for the candidate path. The production session (no
`--keep`, its own root) still has its own copy of this test to do.

## 2026-12-08 - the amplifier is not the missing piece; one control reads backwards

Played the 1760 Hz track at 43 % and 24 % with the camera microphone running
for 40 s each: the tone is caught at the onset and then not at all, while the
ring keeps its peak at 2 800-2 900 and `hw_ptr` keeps moving. Same result as
before, now at a listenable slider position, so this is not the volume curve.

Sampled the ES9018 every two seconds for 24 s of playback: `0x07` 0x80 (play,
no mute), `0x0f`/`0x10` 0x0f, `0x11` 0xff - nothing changes at the moment the
sound stops.

One thing does look wrong: `DAC_AMP_POWER__` (tinymix 59) reads `Off >On` for
the whole of playback and plain `On` once playback has stopped. The amp is
therefore reporting itself off exactly while it should be driving headphones.
Next step is to pin that down: read the control before, during and after
playback with both `tinymix 59` and `amixer -c 0 cget`, and if the driver really
gates the amp on play, that is the bug.

## 2026-12-08 - the crash screen is ours, and it now says where

`Segmentation fault / addr 00000a66 / hold power to restart` is
`system-fiio-m6.c`'s SIGSEGV handler, not Android. `0x00000a66` is the faulting
address, so the access was a byte or a halfword 2 662 bytes into a null pointer -
a field of a big struct reached through a null pointer, not a call.

The handler now also prints and appends `pc` and `lr` to
`<root>/sloppy/crash.log`, so the next crash names the instruction instead of a
screen nobody can photograph (`2b18dcbfdd49`).

Not reproduced: three minutes of `shot`/`wifi`/`bluetooth`/`status`/`next`/
`prev`/`toggle` while playing left `dmesg`'s crash count unchanged at 2 and no
`crash.log` appeared.

Separately, the kernel prints `samsung-i2s: Unable to configure i2s gpio as
default` from our own thread at every playback start - the I2S pins failing to
switch to the audio function. Worth following for the sound that stops after a
few seconds.

## 2026-12-08 - what the mixer says while the tone plays, and one open mismatch

A full `tinymix` dump once a second for eight seconds of playback, and the
clocks read at the same time:

- `AudioMixer CH1 Mixer En` On, `AudioMixer Mixer En` On, `CH1 DOUT Select`
  AIF4IN, `CH1 XFS` 64fs - all steady, nothing reverts. The earlier "Off >On"
  was tinymix printing the option list with `>` on the current value.
- `d1_dispaud_mi2s` 90 316 796 Hz, enabled, prepare 2/2, unchanged for 14 s;
  `d1_dispaud_mixer` 22 579 199 Hz, enabled.
- No `audio: N underruns` line in 100 s of playback, so the writer never
  starves.

One mismatch stands out: `hw_params` is 44 100 Hz S16, while
`AudioMixer CH1 Master PCM Sample Rate` reads 8KHz and only offers 8, 16, 24 and
32KHz (`tinymix` takes the index: `3` is 32KHz). Whether the music path goes
through that mixer or around it via AIF4IN is not settled; setting it to 32KHz
and replaying heard nothing, but that run's playback start is itself in doubt.

Also worth recording: Android's own `tinyplay` on the same device, same file,
produces the same result - toneless recording after the first second - so this
is not a fault in our player's PCM code.

## 2026-12-08 - soak monitor: a rotated log no longer hides faults

`utils/m6-hosted/soak-monitor.sh` remembered a byte offset into the player's
log and read only what came after it. A log rotated or truncated mid-run is
shorter than that offset, so every line of the new file was ignored until it
grew back past the old size - which for a fault line means never.

Now a shorter file resets the offset to zero and the run reads it from the top.
`tests/run-soak-monitor-test.sh` has a case that prefills a 60-line log, rotates
it, writes only an XRUN into the new file, and asks for the abort: it fails
(`got '0' want '1'`) against the old script and passes with the fix.

## 2026-12-08 - volume boundary: centibels, and a review catch

`HOST_VERIFIED`; physical mute/audio still pending.

The M6 codec metadata is whole dB (`-74..0`), but `audiohw_set_volume()` is
called in **centibels**: `sound_set_volume()` multiplies the setting by 10
before it gets there, so the real bottom is `-740` cb. The original
`<= -740` mute test was correct.

A first attempt compared against `sound_min(SOUND_VOLUME)` without the
`* 10` and was committed (`f3fcb39`) before independent review; it would
have muted everything below -7.4 dB. chatgpt-use caught it. The corrected
driver restores the centibel boundary, caches `PCM_MUTE_LEVEL`, and keeps
one conversion point (`sound_min(SOUND_VOLUME) * 10`). No release was built
from the bad commit; the clean ARM build must be redone from this tree.

`tests/run-codec-test.sh` builds the real driver with stubbed ALSA/mixer and
checks -740 -> `PCM_MUTE_LEVEL`, -730 stays a level, -300 survives, values
below/above clamp, and unmute restores the stored level: PASS.

The 101-position slider cannot be one-to-one on a 75-step attenuator. The
pure mapping is now in `apps/sloppy/sloppy_volume.h` and
`tests/run-volume-mapping-test.sh` proves: 0 % = bottom, 100 % = old
ceiling, monotonic, no jump over one percent of the range, every reachable
raw value round-trips exactly (`raw -> pct -> raw`), and all 101 positions
are exact on a 741-step grid. On the M6 several neighbouring percentages
share a dB level; the readout canonicalises to the upper one, so the number
can move by one without a loudness jump. The full host suite passes (`77`
skips only the Mac-only art harness). A live simulator sweep of all 101
positions set each value and read it back: 0 -> 0, 100 -> 100, never more
than +1 position, monotonic, no gaps.

### Saved volume vs volume_limit (fixed)

`apps/settings.c:sound_settings_apply()` applied the saved
`global_status.volume` without clamping it to `global_settings.volume_limit`.
The M6 does not define `PLATFORM_HAS_VOLUME_CHANGE`, so that path runs at
boot; a saved volume above the configured limit could start louder than the
limit before the UI's `setvol()` clamps. It now clamps before `sound_set()`.

`tests/run-saved-volume-test.sh` boots the simulator with a synthetic
`config.cfg` (`volume: 0`, `volume limit: -37`): before the fix `/api/now`
read 100 %, after it reads 50 %. It also boots with a saved `INT_MIN` volume
and an `INT_MIN` limit and expects 0 %, not a wrapped 0 dB. The test skips
cleanly when no simulator is present.

The follow-up review found the matching overflow: `sound_value_to_cb()`
multiplies by 10, so an unvalidated `INT_MIN` saved level would overflow.
`sound_set_volume()` now clamps to `sound_min/max` before the conversion,
`setvol()` clamps the limit to the codec range, and `sound_settings_apply()`
applies volume before balance so the zero-initialised prescaler never runs at
full scale. `audiohw_postinit()` also respects an already asserted mute.

Clean ARM cross-build from `e726967` in a detached worktree:
`rockbox.m6`, 11 427 036 bytes, SHA-256
`b64b51b3a533363fce71f4596ca2f63798181e561aab3623ba0e8c625acb8e2e`.
Host-built and symbol-clean enough to link; not deployed to the device.

## 2026-12-08 - one-shot Linux boot and the production gate

`DEVICE_VERIFIED` for selector/boot/watchdog; player launch not reached.

Armed `/cache/compasos/boot-once` (`M6_LINUX_ONCE_V1`, root:root 0600),
rebooted, and pulled `/proc/1/comm` = `init` with boot id
`e198decb-14ec-4668-9d58-96c2f1780708`; the root is p43 mounted at
`/compasos/root`. ADB was up; `/run/dropbear.pid` and the WiFi/DHCP service
logs existed. No player UI: `/data/m6-gate.log` repeated
`gate: held: no matching committed triple`, so the production gate refused
the uncommitted artifact, as designed. No marker bypass was attempted.

The selector consumed the flag; the 180 s watchdog returned to Android
boot `9ea03352-edeb-4fad-8efe-3b7729a553b1` with `/cache/compasos/boot-once`
absent. The default marker is still 0644 and therefore ignored. To run a
candidate player, use the committed deployment or App mode, not the gate.

## 2026-12-08 - profiler units and a stable host test

`HOST_VERIFIED`. The profiler reads each sysfs node in its confirmed unit
(9000 uA = 9 mA), keeps raw uV/uA beside converted columns, leaves absent
nodes empty and measured zero as zero, accumulates discharge energy in mWh,
and identifies the player through the supervisor's launcher. The host test
now waits for a stable sample window; three consecutive runs and the full
suite pass.

## 2026-12-08 - the alpha.4 player starts and draws on the M6

`DEVICE_VERIFIED` (startup and display; not analog audio). The exact
`rockbox.m6` from alpha.4, sha256
`b64b51b3a533363fce71f4596ca2f63798181e561aab3623ba0e8c625acb8e2e`, ran
under the native init through `m6-gaba-launch-new` with the candidate flag:

- `M6_CANDIDATE STARTUP exit=137 deadline=1 display_ready=1 frames=200`.
  `exit=137` is the launcher's SIGKILL at the 60 s deadline, not a player
  crash; `STARTUP` is the expected verdict for a deadline-limited run.
- `M6 pcm: mmap ready rate=44100 period=4096 buffer=16384`,
  `dma_start addr=... size=4096 rate=44100 fd=11 dev=hw:0,0`, `START`, and
  `source ended queued=8192 started=1 draining=1` — the digital path played
  a track to its end in the candidate session.
- The isolated tagcache scanned `/Music` on the real card read-only.

Recipe that worked: a static ARM `m6-gaba-launch` built from
`utils/m6-hosted/m6_gaba_launch.c`; the card partition has no node in the
static `/dev`, so the session did `mknod /dev/mmcblk1p1 b 179 33`, mounted
`/dev/mmcblk1p1` read-only vfat, and passed the mount point to
`--card=`; a one-shot `::once:` line in `/etc/inittab` started it. The
temporary inittab line was removed after the run.

Two device-image defects surfaced. The static `/dev` of this rootfs contains
17,039 `loop*` nodes against 19,200 total inodes, so the filesystem reached
`Free: 0` inodes while still having free blocks and `boot-once` failed with
`No space left on device`. Removing 3,588 of the unused loop nodes restored
3,644 inodes. A rootfs for other devices must not pre-create more than
`loop0`-`loop7` (and `loop-control`). Second, the missing `mmcblk1p1` node
should be created by the init or by mounting devtmpfs, not by each harness.

Physical mute and analog output are still `BLOCKED_EXTERNAL`: this run proves
the build, the display, and the PCM ring, not what leaves the DAC.

## 2026-12-08 - A-B repeat: the test passed, the review said NO-GO, it was reverted

The upstream decoder-accurate A-B core was ported in `d28b749`: the codec
turns back to A when it decodes B, with no flush and no gap, and the upstream
260-line synthetic test passed (`abrepeat: PASS`). The full host suite passed
with one expected Mac-only skip, and the simulator built clean.

The independent review returned **NO-GO**, with two P0s: an unconditional
PCM/DSP flush and seek handshake on an internal turn, and an MP3 frame lost at
the loop boundary because `mpa.c` reports elapsed before inserting the frame
and the seek path resets `framelength`. Four P1s followed: a pending turn
surviving marker changes or repeat-off, the 1000 ms window misreading a short
explicit seek as a decode crossing, markers not owned by their track, and a
synthetic harness that never exercises the real seek/codec paths or the M6
config. The port was reverted in `b9e4fb1`; the work and test are preserved on
`abrepeat-review-d28b749` for a corrected attempt. Nothing from it is in the
alpha.4 lineage.

## 2026-12-08 - art tests run on the M6 simulator; two skips become real passes

`run-art-scaled-test.sh` and `run-art-wall-test.sh` no longer read a saved
`compile-sloppy.log`. They compile from `art-test-flags.sh`, which uses the
current `sim-build` include paths and `liblvgl.a`, with the M6 config
(`-DFIIO_M6_LINUX -DSIMULATOR`).

Running the scaled test exposed a harness bug before it could say anything
about the player: its path shim prefixed only `/.rockbox`, so a thumbnail
under `/.gabagoolos-m6` was looked for at the host root and the first
`sl_art_apply_scaled_async` returned false. With the prefix fixed, all cases
pass, including the deleted-box, busy-slot and USB-settle cases. The wall test
uses the same flags and passes all picture and boot-logo cases.

`run-art-suites.sh`: **passed=16 failed=0 skipped=0**. `run-all-host-tests.sh`:
**all host tests pass**, with no skips. The `ASAN=1` path now skips with a
clear reason when the host has no AddressSanitizer runtime instead of failing
at link time.

## 2026-12-08 - CI builds the simulator; a skip now fails the job

The GitHub workflow no longer runs on a bare runner with no `sim-build` and
turns `rc=77` into a warning. It installs SDL2 and ffmpeg on Ubuntu 22.04,
configures and makes `fiiom6linux` in a sibling `sim-build`, then runs
`tests/run-all-host-tests.sh` with no skip tolerance.

Run `48009535714` (commit `73b7015`): **green** in 4m4s, with the simulator
build, the full regression suite and the documentation-link check all passing.
Reaching that needed four host-portability fixes the Fedora machine had hidden:
the art tests linked `strlcpy`/`strmemccpy` from the firmware tree, the
metadata test did the same, the Vorbis consumer test generated its shared
`/tmp/vorbis_tags.inc` when cold, and `sanflags.sh` prefers the extracted
Fedora runtime before a GCC linker script that points at a missing
`/usr/lib64`.

## 2026-12-08 - sim playback check: 9 of 9 tracks on the current HEAD

`tests/sim-playback-check.sh` played WAV, FLAC, MP3, AAC, Ogg Vorbis, Opus,
ALAC and the two 30 s files through the running simulator's own `/api`. The
position advanced to the end of each short file and past five seconds of each
long one; all nine report PLAYED, exit code 0.

The check needed two corrections before it could say that: a fixed 3-poll
"stall" tripped on SDL's dummy audio driver holding the position for a few
seconds, and `len * 80%` is unreachable for a 30 s track in a 10 s window. It
now allows five seconds without movement, caps the demand at five seconds, and
waits for a track to load (with one retry) instead of reading the previous
track's empty state. An empty length is now a failure, not an unknown pass.

## 2026-12-08 - G3 checked download: host test passes, independent review says NO-GO

Ported v1.5's `sl_net_dl_start_checked()` with Range continuation, 200/206/416
handling and certificate-failure refusal, plus a standalone host test. The test
passes (`PASS: checked HTTPS downloads: ...`), and the full host suite is green.

Independent review returned **NO-GO for production**: the Audiobookshelf caller
still uses the old downloader; `stop`/`done` are `volatile`, not atomic; stop
can block for DNS/TLS/send time rather than one second; 416 is treated as whole
without checking the remote size; 206 does not validate `Content-Range`; an
empty 200 leaves a stale part; and the fake HTTP layer never exercises real TLS
certificate rejection or cancellation. The work is preserved on
`g3-checked-download-review` (`10f385b`), not merged into the M6 line.

## 2026-12-08 - album shuffle layout and its property test

Imported upstream's `sloppy_albumshuf.h` and `album_shuffle_test.c` unchanged,
with the runner adapted to this host's sanitizer layout. The test lays out
3/12/60/400 albums (38 to 3,560 songs), checks one play per song, disc/track
order inside an album, the playing album first, repeatability from the same
seed, the single-album refusal, folder-name track parsing and the
`playlist_reorder` index walk. `run-album-shuffle-test.sh` passes under
ASan+UBSan; the full host suite is green.

This is the layout core only: `sloppy_shuffle_albums`, the three-state shuffle
control and the queue/UI wiring are not in the M6 tree yet, so it is
HOST_VERIFIED and not user-visible.

## 2026-12-08 - transport regression on the current HEAD: 13 of 13

`tests/api-transport-check.sh` passed all thirteen state-readback checks on the
simulator: play, pause freezing the position, pause reporting stopped, resume
moving it, volume down/up, next and prev across real tracks, shuffle both ways,
repeat cycling, and seek. Every check reads `/api/now` after the command.
HOST_VERIFIED; no device boot was involved.

## 2026-12-08 - release packaging is checked, not assumed

`tests/run-release-packaging-test.sh` builds a throwaway git repository, runs
`make-release.sh` on a fake player and verifies the manifest's SHA-256, commit,
upstream target, `SHA256SUMS`, the tarball member, and that a dirty tree, a
pre-release name and a stable name without `M6_STABLE_GATE=verified` are
refused. It avoids the real checkout so it also runs when that checkout has
uncommitted work. HOST_VERIFIED; it does not prove an ARM binary boots.

## 2026-12-08 - the ARM player now builds from a clean checkout in CI

`tools/configure --target=fiiom6linux --type=n` plus the Bootlin
`armv7-eabihf--musl--stable-2024.02-1` toolchain (GCC 12.3) builds
`rockbox.m6` from a clean tree. Two local runs produced the same 11,451,624-byte
binary, SHA-256 `da10447f2e789d83ac86878249fce356890d51e83bba68a4fe7e03aebfea15fe`;
`file` says ARM EABI5, and the R1 updater guard strings are absent. CI's artifact
for the current source is `59ffcfda…`, and a rerun of the same CI run produced
the same hash, so the CI build is repeatable. A local build of that source
(`cf519767…`) still differs from CI: `-ffile-prefix-map` removes checkout and
build paths, but not every environment input. Local/CI bit-reproducibility is
therefore still open; the build and the CI rerun are not.

One portability fix was needed: Bootlin's musl headers hide the time32
`SYS_clock_gettime`, so `pcm-m6.c` defines it as 263, the M6 kernel's actual
clock syscall. The new `cross` CI job performs this build and runs the guard.

## 2026-12-08 - the clean-build player boots and draws on the M6

`DEVICE_VERIFIED` for startup and display only. A local build with the same
clean recipe, SHA-256
`da10447f2e789d83ac86878249fce356890d51e83bba68a4fe7e03aebfea15fe`, was copied
to the candidate path, launched by a one-shot `::once:` inittab line under the
native init, and returned to Android on its own. The session log records
`M6_CANDIDATE STARTUP exit=137 deadline=1 display_ready=1 frames=200`; the
`exit=137` is the launcher's deadline kill, not a player crash. Android boot
`4e131392-0e8f-482b-b89f-bc51016800ce` came back with
`sys.boot_completed=1`; `/cache/compasos/boot-once` was consumed and the
temporary inittab line was removed. No analog audio was tested.

## 2026-12-08 - the CI artifact itself boots and draws on the M6

`DEVICE_VERIFIED` for startup and display only. Downloaded the `m6-rockbox`
artifact from CI run `48021224150`, SHA-256
`59ffcfdaeaa00f8d787df68e1bf24413ea15e0cf6644f2c9d53f1adc52ef41bb`, installed
it at the candidate path and booted it the same bounded way. The session log
records `M6_CANDIDATE STARTUP exit=137 deadline=1 display_ready=1 frames=200`.
Android boot `a1801dda-29dd-4304-8461-d5e0e1d01c8a` returned with
`sys.boot_completed=1`; the one-shot marker was consumed and the temporary
inittab line was removed. No analog audio was tested.

## 2026-12-08 - power profiler: charging rows no longer add discharge energy

`HOST_VERIFIED`. On the attached M6, `battery/status` was `Charging` while
`ac/online` was 0, so `ac/online` cannot decide whether a row is a discharge
sample. `power-profile.sh` now accumulates mWh only while
`battery/status=Discharging`; a charging row with a negative current still
keeps its valid mW sample but adds zero energy. A positive current while the
gauge says `Discharging` is also counted (the status owns the direction, not
the current sign). The fake-sysfs test covers both discharge signs in addition
to fixed units, 9 mA, zero, negative, missing current and the existing
discharge case; `run-power-profile-test.sh` passes. No real discharge baseline
exists yet; the unit remains on USB.

## 2026-12-08 - six generated codecs play to the end on the simulator

`HOST_VERIFIED`. `tests/run-sim-playback-test.sh` generates MP3, FLAC, WAV,
AAC/M4A, Vorbis and Opus files in a private root, starts its own simulator and
runs `sim-playback-check.sh` over the scanned ids. All six report `PLAYED`,
with the reported position reaching the end of the file (6/6, rc=0). The check
is part of `run-all-host-tests.sh`; it proves the decoder and position path on
the host, not analog output or the M6 device.

## 2026-12-08 - transport now runs against a freshly generated card

`HOST_VERIFIED`. `tests/run-sim-transport-test.sh` generates six throwaway
files, creates the pairing token where the simulator actually reads it
(`<root>/.rockbox/sloppy/remote-phones`), starts its own simulator and runs
`api-transport-check.sh`: play, pause, resume, seek, next/prev over a queue,
shuffle and repeat cycles. Result: 13/13, `all transport checks pass`. The check
is part of `run-all-host-tests.sh`, so the CI host job now exercises a
user-facing playback path instead of only unit suites. This does not test the
M6 device, gapless playback, or queue replacement on hardware.

## 2026-12-08 - dma_start now names the track and codec

`SOURCE_VERIFIED` only. `pcm_play_dma_start()` now logs
`track=<mp3entry.path> codec=<codectype>` beside the existing size/rate fields.
The clean Bootlin ARM build passes and contains the new format string; SHA-256
`e99cea5c89ec704a68ced7189c73ec6a652e438943fa0da9ec0e649f09e345a6`. This gives
the soak monitor a track-change signal and lets a format-specific test attribute
a decode; no device playback was run with this binary yet.

## 2026-12-08 - hide apps: file format and UI toggle now host-verified

`HOST_VERIFIED` on the simulator. The v1.5 "hiding apps" behaviour is ported
to the customized home: `apps.txt` keeps the existing order, then a `-` line,
then the hidden ids. An older reader stops at `-`, so it still sees a valid
order. `sloppy_apps.h` owns parsing and formatting, and
`apps/sloppy/tests/apps_test.c` checks an old file without `-`, a new file with
hidden ids, round-trip, duplicates, out-of-range ids and a refuse-to-truncate
buffer; `tests/run-apps-test.sh` passes and is part of
`run-all-host-tests.sh`.

On a 480x800 simulator, tapping the Files row on "Arrange apps and games"
dimmed the row, changed the eye to the closed glyph and wrote `-`/`0` to
`apps.txt`; a restart kept Files hidden, and a second tap restored it. This
also found and fixed a real test-channel defect: `m6_cmd_file()` now
truncates the take before unlinking it, and `m6_cmd_poll()` no longer returns
while an empty or undeletable take exists, so one command is not replayed many
times. A two-second click at the row produced one `cmd: tap` line and one
state change, not three. `tests/run-cmd-channel-test.sh` now starts its own
simulator and proves one `status` command runs once and a two-line burst runs
twice; it is part of `run-all-host-tests.sh`. The UI path is not yet
`DEVICE_VERIFIED`.

## 2026-12-08 - decoder watchdog is track-scoped

`HOST_VERIFIED` for the state machine. `sl_bad_track_watch()` kept its failure
counter across a track change, so three errors on one file could stop the next,
healthy file after a manual skip. It also had no short-track rule and no reset
on stop. The state machine now lives in `sloppy_bad_track.h`: a path change,
stop, or half of a short track clears the count; a long track past 3 s clears
it; error-counter restarts are safe. `apps/sloppy/tests/bad_track_test.c` and
`tests/run-bad-track-test.sh` cover the skip, short-track, stop, repeat and
counter-restart cases. The behaviour is not yet `DEVICE_VERIFIED`.

## 2026-12-08 - native production gate starts and the player is audible

`DEVICE_VERIFIED` for the native boot path, with one important correction: the
earlier candidate runs were not this path. The candidate `::once` hook and the
private Android root were removed; the selector then used
`/etc/m6-gabagool-default` (mode 0600) and `/etc/m6-bootstrap-verified`.

The production gate had no committed triple, so it held forever
(`gate: held: no matching committed triple`) and the 180 s watchdog returned
Android. A `RESTORED` baseline was created from the current live files, with
`/data/m6-deploy/prod/committed.sha256` listing their SHA-256. This is not an
`ACCEPTED` candidate and installs no new bytes.

After the next cold boot the gate logged `gate: starting supervisor` and the
player process was:

```
libc.so ./opt/gabagool/rockbox.m6
Uid 0, Gid 1023, VmRSS 23028 kB, Threads 4
```

The PCM device was open and running:

```
state: RUNNING
owner_pid: 1625
format: S16_LE
channels: 2
rate: 44100
buffer_size: 16384
```

The owner confirmed audible music; the selector stayed in Linux past its 180 s
watchdog (uptime > 500 s). `/sys/class/graphics/fb0/{virtual_size,bits_per_pixel}`
read `480,800` and `32`. Later the PCM moved to `SETUP` with `delay 0`, which is
consistent with the queue ending, not a decoder failure; a new playback start
is needed to distinguish idle from a stuck stream.

Native `adb shell` cannot execute `/system/bin/sh` because the stock p42
`/system` mount is `noexec`. Root is nevertheless available over USB SSH:
`adb forward tcp:32222 tcp:2222` then `ssh -p 32222 root@127.0.0.1`
(`uid=0`).

A proposed evdev injector was rejected: `write()` to `/dev/input/event2`
reports a full 16-byte write, but a second reader on that node sees no event
(the player is the only consumer). A synthetic volume/power/touch sequence
therefore cannot be credited as a control test. The screenshot that was
read back is real and showed the Wi-Fi page (`hellyeah`,
`192.168.50.226`) and track `test48k` at 480×800, and a 60 s sample after
playback showed `VmRSS=14084 kB`, 4 threads and PCM `RUNNING` → `SETUP`; the
trigger for both was not independently controlled. Physical buttons, touch
navigation and a long-queue soak remain unverified.

## 2026-12-08 - debug-manifest command channel controls a current player

A separate debug manifest (`/data/m6-deploy/debug`) and a debug-only launcher
carrying `M6_CMD=1` were used; the production manifest and production gate were
not touched. The first debug run used the old production `rockbox.m6`, which
answers only `voldown`; `play` was logged as `cmd: play 0 3` but did not create
a queue. The current local ARM player (`m6-arm-active/rockbox.m6`, SHA-256
`a525a66a…`) was then copied over the player path for the debug session only,
with the original copied to `/run/rockbox.prod`
(`fbc43810…`) and restored afterwards.

With the current player the command channel reported:

```
library read finished: 3 songs, 2 albums
cmd: play 3 from 0 of 3
play 3 tracks from 0: /Music/Floor1.mp3
track: /Music/Floor1.mp3
play: sound within 1091 ms of a list started
PCM state: RUNNING, owner_pid 17554
next -> track: /Music/test48k.mp3
play: sound within 404 ms of next
next -> track: /Music/test44k.mp3
play: sound within 332 ms of next
cmd: voldown
cmd: voldown
cmd: volup
screenshot saved: /Screenshots/gabagoolOS 2026-12-08 at 22.12.55.png
```

The screenshot read back shows the home screen with volume `95` (100 before
two down and one up), battery 100%, Wi-Fi connected. `next` advanced through
the three tracked files and the PCM stayed `RUNNING`; `prev` reached the start
of the queue and the log ended with `track: -`. This is a controlled
queue/volume/next/prev result, unlike the earlier evdev injection.

The debug session was stopped and all debug files were removed. The original
production player was restored (`fbc43810…`), `/etc/m6-brain.sh` was restored,
and the production supervisor/launcher/player came back. The current player
still has not been promoted; physical button/touch behaviour and a long soak
remain unverified.

A second debug session with the current player ran a 300 s queue soak. The
queue was restarted every 30 s; the player stayed at 4 threads and
`VmRSS=22604 kB` for all ten samples, with PCM `RUNNING` throughout. This is a
5-minute soak, not a long-queue or thermal soak. The production triple was
restored afterwards (`fbc43810…`, `e661581d…`, `88afa9d4…`) and the production
player was running with PCM `RUNNING`.

A third debug run exercised the current player's transport through the same
command channel. `status` reported `flags=1` while playing; `toggle` changed it
to `flags=3` and back to `1`; `seek 5000` moved the position; `voldown` changed
`vol=95` to `92`, and `volup` returned it to `95`; `next` changed `track:` to
`/Music/test48k.mp3` and `prev` returned to `/Music/Floor1.mp3`. PCM stayed
`RUNNING` (`owner_pid 21614`) throughout. The debug session was then removed
and production restored (`fbc43810…`, state `RESTORED`).

## 2026-12-08 - physical controls confirmed by the user

After the production restore, the user reported **"все работает"** for the
requested physical set: power, volume up/down, play/pause, next/previous and a
touch on a home-screen tile. This is `USER_VERIFIED`, not a tool-captured
event: no SSH command or synthetic evdev write was involved. The production
triple remained `fbc43810…` / `e661581d…` / `88afa9d4…` with
`/data/m6-deploy/prod/state=RESTORED`.

This closes the physical-button/touch gap for the current production player.
It does not close the production `ACCEPTED` flow, installer/recovery tests or
a long thermal soak.

## 2026-12-08 - Wi-Fi latency and Bluetooth hard blocker

Wi-Fi connected on 2.4 GHz (BSSID `fc:34:97:8b:0a:c0`, channel 2422,
`RSSI=-25`, link speed 72 Mbit/s). The host's ping to the same AP averaged
0.6 ms with 0% loss; the M6 averaged 738 ms over 100 pings with 0% loss, and a
20-packet internet ping lost 5%. Changing `scsc_wlan/lls_disabled` to `Y` and
`device/power/control` to `on` made it worse (63% and 100% loss); both were
restored to `N`/`auto`, followed by a reassociate. `wpa_cli get/set power_save`
returns `FAIL`, so the driver exposes no power-save control through
`wpa_supplicant`. This is high latency, not a disconnect, and no permanent
configuration change was made.

A longer 300-packet A/B settled the parameter question: `lls_disabled=N` with
`power/control=auto` gave 0% loss, 531 ms average and 89 duplicates;
`lls_disabled=Y` gave 3% loss, 911 ms average and 44 duplicates. `N`/`auto` is
retained. The latency and retransmissions remain, so Wi-Fi is connected and
loss-free but not yet stable enough to call good.

Bluetooth is not a userspace-only fix. `scsc_bt` is loaded as a built-in
driver, but `/sys/class/bluetooth` is empty, there is no HCI device, and
`/proc/kallsyms` has no `hci_register_dev`, `hci_alloc_dev` or `l2cap_init`.
`/proc/config.gz` is absent, `/system` is not exposed, and the native tree has
no hciattach/btattach/bluez tools. The kernel therefore lacks the Bluetooth
core; enabling BT requires a kernel rebuild with `CONFIG_BT`/HCI support and
the matching firmware, not a launcher or supplicant change.

A 10-minute production soak completed during this check: all ten samples
showed 4 threads, `VmRSS` settled at 21788 kB, and PCM `SETUP` after the queue
ended at five minutes.

## 2026-12-08 - Correction: Bluetooth works through raw H4; no kernel rebuild

The previous "Bluetooth hard blocker" conclusion was too strong. `scsc_bt`
does not register an HCI device, but it exposes `/dev/scsc_h4_0` (char 246:0,
root-only). `/usr/sbin/m6-bt-snapshot --self-test` passed, and its real probe
opened the char device, completed HCI Reset 0x1001, Read Local Version 0x1009
and one bounded Classic Inquiry with status 0x00. No kernel Bluetooth core is
needed for a userspace H4 host stack.

A classic-only BlueKitchen BTstack build now drives that device through a
custom `btstack_uart_scsc.c` (no termios, partial-write and fragment handling).
It reached `HCI_STATE_WORKING` on `40:ED:98:11:11:4D`, completed inquiry, and
paired with a Linux BlueZ sink. A2DP log evidence:

```
L2CAP_EVENT_CHANNEL_OPENED status 0x0 psm 0x19
A2DP Source: Connected ...
A2DP Source: Received SBC codec configuration, sampling frequency 44100
A2DP Source: Stream established ...
A2DP Source: Stream started ...
```

The host created a `bluez_input` stream and captured the TV monitor. Before
fixing `btstack_audio_generator.c`, the 2-channel phase advance doubled the
tone (888.9 Hz dominant, 441.0 almost absent). After moving phase advance
outside the channel loop, the same capture had 654 DFT amplitude at 441 Hz
versus 4.7 at 888.9 Hz. Wi-Fi stayed associated with 0% loss during the A2DP
stream, although latency was still in the hundreds of milliseconds.

Reproducible build and source are in `utils/m6-btstack/` (BTstack commit
`24af56ab84093374973643715688701d93047475`, classic-only config, SCSC UART,
phase fix, build script checked against a clean `git archive`). This is a
transport/probe result, not a player feature: the GabagoolOS player does not
route PCM to A2DP yet. The temporary host A2DP-sink config, pairing and
discoverable state were removed after the test.

The earlier Wi-Fi latency result remains unchanged: connected and loss-free at
`N`/`auto`, but 531 ms average and 89 duplicates per 300 pings. Bluetooth and
Wi-Fi coexistence during A2DP still needs a longer soak before either is called
stable.

## 2026-12-10 - Bluetooth and Wi-Fi are lifecycle-independent (measured)

Bluetooth audio plays from this build again: the repo's own BTstack demo
(`utils/m6-btstack`, binary `dded24ee3ec5…`, peer `50:5E:5C:2D:4C:02`) reached
`HCI_STATE_WORKING`, SSP `pairing complete, status 00`, `Stream established`,
`Stream started` - SBC 44100 on the Marshall Emberton, tone audible to the owner.

That also retires the earlier "the radio refuses, hardware failure" verdict: the
same node answers full HCI and runs A2DP when driven by BTstack. The
`Inquiry -> 0x04 Hardware Failure` result belongs to the ad-hoc Bumble probes and
the TCP bridge, not to the controller.

### Wi-Fi toggled under a live A2DP stream

| cycle | result |
|---|---|
| 10 x (`wlan0` down -> up) | PASS every time: operstate `up`, carrier 1, IPv4 back in 2-15 s |
| BT process across all cycles | survived, stream never interrupted |

An earlier 10-cycle run reported some FAIL rows only because the script waited 8 s
after `up`; with a real wait the same sequence is 10/10. The transition itself is
fine, the assertion was too short.

### Bluetooth toggled under a live Wi-Fi association

5 x (TERM -> restart the demo on a live Wi-Fi link): every cycle reached
`HCI_STATE_WORKING`, paired, and logged `Stream started` twice; Wi-Fi stayed `up`
with its address throughout.

### Known cost, not a break

Wi-Fi RTT during A2DP is ~181 ms average (one run 998 ms) against ~18 ms idle, with
0-1 % loss. Both radios share one SCSC chip, so this is arbitration cost, not a
mutual destructuring. `power_save off` was already measured to not change it, and
this chip exposes no coexistence parameter under `/sys/module` (`scsc_bt` has only
service knobs). Treat it as an optimization item.

Device-side note: `ip link set wlan0 down` also drops a Wi-Fi SSH session, so these
toggle tests must run over the USB adb forward (`adb forward tcp:32222 tcp:2222`).

## 2026-12-10 - A2DP starves Wi-Fi on 2.4 GHz channel 4; ACL/bitpool tuning helps but is not stable

The M6 associates at **2427 MHz (channel 4)** - inside the BT hopping range - and there is
no 5 GHz AP in range, so coexistence cannot be solved by moving bands.

3000-ping runs at 100 ms while an A2DP SBC stream played, back to back on the same AP:

| config | loss | avg RTT | max |
|---|---|---|---|
| baseline: bitpool 53, no ACL cap | 15 % | 1895 ms | 5695 ms |
| bitpool 35, `MAX_NR_CONTROLLER_ACL_BUFFERS 2` | 9 % | 1282 ms | 5332 ms |
| bitpool 35, `MAX_NR_CONTROLLER_ACL_BUFFERS 1` | 0 % (first run), 7 % (rerun) | 368-841 ms | 2350-5863 ms |
| BT stopped (control) | 0 % | 57 ms | 1685 ms |

So the consultation's two P0/P1 knobs are real: bitpool 53->35 plus an ACL cap cut loss
from 15 % to 7-9 % and RTT from 1895 ms to under 1300 ms. They do not make it stable - the
identical binary produced one clean run and then 7 %, which points at a stateful factor
(firmware coexistence state or AFH map) rather than pure queue pressure.

`power_save off` measured separately: 7 %, 7 %, 16 % - no effect.
Wi-Fi never deauthenticates during any of this: `operstate up`, `carrier 1`, address held.

### Build note (cost two failed runs)

The BTstack Makefile ignores an exported `CC` and uses whatever `cc` resolves to in PATH.
Pointing PATH at the bootlin prefix silently built an **x86-64** binary (device said
`Exec format error`), and the buildroot prefix lacks a usable sysroot (`stdio.h` missing).
The working invocation is explicit and uses the buildroot sysroot:

```sh
env CC=$HOME/m6-build/output/host/bin/arm-buildroot-linux-musleabihf-gcc \
    AR=$HOME/m6-build/output/host/bin/arm-buildroot-linux-musleabihf-ar \
    PATH=$HOME/m6-build/output/host/bin:/usr/bin:/bin \
    make -C port/posix-h4 -j4 a2dp_source_demo
```

Also: `btstack_config.h` is not a dependency of the objects, so a config change needs
`make clean` or the binary hash does not move. And `git checkout` of the demo source
resets `REMOTE_ADDR_STRING` to the upstream default - check the compiled peer address
(`strings <bin> | grep <mac>`) before a run, or the demo pages a stranger.
