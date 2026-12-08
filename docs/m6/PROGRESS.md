# M6 progress / resume checkpoint

### The device was measurable all along (`76ac9ac`)

The M6 sat at load 278 with 437 leaked watchdog copies, and that was written down
as blocking every device task until someone rebooted it by hand. It was not.

The respawner was a process, PID 2126 — the `service.d` loop alive since boot.
The file had been edited and renamed repeatedly; the loop kept running and
spawning. Killing it and its 332 children took load 278 -> 0.63, procs_running
39 -> 2, threads 1246 -> 184, in about three minutes, over ADB as root, no
reboot.

The watchdog now lives in the repo and takes a lock before its poll loop, so a
leaked copy cannot multiply; a dead holder is taken over. Verified on the device:
holder PID 1178, a second copy exits without running.

Lesson worth more than the fix: when a problem "needs a reboot", check whether
the thing that will restart on boot is already running now. Editing its file is
not the same as stopping it.

### Ogg covers: what the size actually means (`244827f`)

`read_vorbis_tags()` set `albumart.size` to "everything from the picture to the
end of the comment", so it covered the tags that followed the picture. It is now
the picture's own length, quoted for the consumer.

Getting there took four rounds of review, each one catching a real mistake:

1. The first attempt refused covers larger than `id3->path`. Wrong: that buffer
   holds a prefix of the comment, not the picture, and `sloppy_art.c` reads the
   picture from the file by offset. A 48 KiB cover worked before and would have
   been lost. Reverted (`1ce776c`).
2. The size was then re-quoted in base64 letters while `stb_start()` reads
   *physical* bytes from `albumart.pos`, page headers included. Restored.
3. The length was measured against the comment *including* the 23-byte tag name,
   so a picture could be announced whose tail was not in the file.
4. The residue test varied the JPEG's end, not the picture's start: with an
   empty description every variant began at the same byte. Fixed with `--desc`.

The lie fixtures were also wrong for a while -- with ~800 letters of comment, a
block declaring 32 bytes more than it holds still fits, so those cases passed
by being rejected for some other reason. They now declare past the comment.

`run-ogg-picture-consumer-test.sh` is the test that would have caught 2 and 3 on
its own: it extracts the consumer's own `stb_ogg_picture()` and decodes the
bytes the tags point at, rather than re-deriving the arithmetic.


## 2026-12-07 - checkpoint before upstream 1.5

Baseline tag `m6-pre-upstream-1.5` = `71392aa`; the branch has since moved to
`5a82ac1`.  Landed today: command-file tail read (no lost commands), device
transport regression on the 60 s card, Ogg tail-page validation, R1 updater
proved absent from the M6 build (source routing + artifact strings, with a
host test), eight redirect hops, and a power profiler whose empty fields mean
"no telemetry" rather than zero.

Analog audio remains the only open P0.  The codec is unmuted (reg `0x07` =
`0x80` during playback), volume registers at max, PCM `S16_LE/44100` running,
I2S clocks at 256fs/64fs, jack detected (`h2w=1`), mixer routed
`CH1 DOUT=AIF4IN`, and the vendor `mixer_paths.xml` from `/system/etc` was
recovered - yet nothing is measurable at the headphone output, including with
the cups against the camera microphone.  `out_sel` toggling does not change
it.  Next method: diff the ES9018 register file against stock Android while it
plays (needs a mode switch and the user present), and read the vendor HAL's
`mixer_paths` route for the M6-specific `.so`.

Integration branch `integration/upstream-1.5-m6` exists with
`docs/m6/UPSTREAM_SYNC.md`: 205 M6 files vs 228 upstream files, 33
overlapping, 14 feature groups ordered by priority.  TLS download
verification cannot be ported yet - no TLS stack in the M6 buildroot.

## 2026-12-07 (later) - soak monitor and the first upstream group

`soak-monitor.sh`: atomic `mkdir` lock, CPU from utime+stime over measured
elapsed time with the kernel's CLK_TCK (busy-loop calibration: 100 Hz), hw_ptr
as the progress signal, no zero fill for missing frames, and battery/SoC
temperature aborts. Two Android shell traps measured and fixed: `${12}` is
`$1`+"2" (needs `shift`), and toybox's `tail -1`/`head -1` print the whole
input while exiting 0 (only `-n 1` works). Device smoke: 4 clean samples with
frames and hw_ptr.

Upstream G4 started: original release year from TDOR/TORY/TOR, MP4
`originaldate`, tagcache `tag_origyear`, magic `0x54434811` (an existing
database rebuilds itself once). `run-meta-origyear-test.sh` drives the real
`parse_tag`; ARM and simulator build.

## 2026-12-07 (evening) - pre-release packaging, one-hour soak started

- `utils/m6-native/make-release.sh` packages a pre-release: player binary,
  `SHA256SUMS`, and a manifest with the artifact hash, the repository commit at
  packaging time, upstream base and target, and the pre-release status. It
  refuses a dirty tree and any non-pre-release name. First package:
  `v1.2.9-m6-alpha.1`, sha256 `f4c94e38de32dd9ace8934cd45327162f81200dd0c86786173f43bbacab57082`,
  which matches the hash the device session log recorded for the same
  candidate.
- Audio history check: `firmware/target/hosted/fiio/fiio_m6/audiohw-m6.c` has
  not changed since 2026-12-05 14:12, the day the owner reported hearing MP3.
  So the present silence is either not a code regression in that file, or the
  earlier report came from a different route. The 255/0 volume scale was
  already excluded by the microphone test, so neither is re-run.
- A one-hour idle soak is running on the device: session
  `/data/local/tmp/soak1h`, monitor with 120 x 30 s samples, CSV at
  `/data/local/tmp/soak1h/logs/soak.csv`. Watch RSS, threads, fds and CPU; the
  monitor aborts on battery <= 10 % or SoC >= 75 C by itself.

## 2026-12-08 00:47 - a soak that can actually last

The ten-minute poweroff that ended every idle run was not the player ignoring
`idle poweroff: 0`: the launcher deletes the candidate scratch at start unless
`--keep` is given, so the seeded `config.cfg` never reached the player. With
`--keep` and the setting seeded, the session is past 600 s at 10124 kB RSS,
4 threads, 15 fds, 11 % CPU, 25 C - flat. Monitor: 120 x 30 s.

## 2026-12-08 - alpha.2 is public, and it says what is broken

GitHub pre-release `v1.2.9-m6-alpha.2` on tag `v1.2.9-m6-alpha.2` (commit
`a959f93`), artifact sha256 `c2be6033...` = 11 427 036 bytes. The same binary
is what runs on the M6 as the candidate right now, so the release and the
device are the same build. Read back after upload: `SHA256SUMS` byte-identical,
`rockbox.m6` re-downloaded and hashed to `c2be6033...`.
The notes lead with what is unverified (no analog audio, no installer, settings
persistence untested, no 24 h soak) rather than burying it.

## 2026-12-08 - alpha.4 is public, and the binary runs on the M6

GitHub pre-release `v1.2.9-m6-alpha.4` on tag `v1.2.9-m6-alpha.4` (commit
`aa630dd`), player sha256
`b64b51b3a533363fce71f4596ca2f63798181e561aab3623ba0e8c625acb8e2e`. The
tagged source was rebuilt clean, packaged with `MANIFEST.txt` and
`SHA256SUMS`, and published; the release notes still lead with the unverified
physical audio and installer.

The same binary then ran on the device under the native init through the
candidate launcher: `display_ready=1`, `frames=200`, PCM `dma_start` and
`source ended` for a 44.1 kHz track, and a tagcache scan of `/Music` on the
real card read-only. This is `DEVICE_VERIFIED` startup and display, not an
analog proof; the physical mute remains the external P0.

The recipe is now known: mknod the missing `mmcblk1p1`, mount the vfat card
read-only, pass the mount point to `--card=`, and pass `--keep` when a seeded
`config.cfg` must survive the start (without it the launcher resets the
candidate scratch). The rootfs image had 17 039 `loop*` nodes against 19 200
inodes, which left zero free inodes and made `boot-once` fail with ENOSPC;
the unused nodes were removed on the device (16 991 inodes free now) and the
image must stop at `loop0`-`loop7`.

## 2026-12-08 - alpha.5 is public

GitHub pre-release `v1.2.9-m6-alpha.5` on tag `v1.2.9-m6-alpha.5` (commit
`0988d7d`), player sha256
`a72cfaabec48bc6036e561da9b821cbf4e255641fe4dd0d56a0fc34a3f6420e8` = 11 451 624
bytes. A clean Bootlin rebuild from that source produced the same sha256; the
tagged tarball was re-downloaded and checksummed to
`a494ad3812365ab0dc5ce5a213f558221722bf150dc13f9d997ecb43ca25036d`.
It carries the upstream 1.5 hide-apps feature and the command-channel replay
fix. Host and simulator tests pass, including the new hide-apps persistence
test and `run-cmd-channel-test.sh`; CI is green on both the development and
integration branches. Hide apps is not `DEVICE_VERIFIED`; analog audio,
physical mute, the installer/recovery path and a full playback soak remain
unverified, so this is still a pre-release.

## 2026-12-08 - pre-releases withdrawn

The owner's release policy is stable-only. The GitHub alpha releases
(`v1.2.9-m6-alpha.2` … `alpha.5`) and their tags were deleted; the repository
now publishes no pre-release. `make-release.sh` accepts only `vX.Y.Z-m6` and
requires `M6_STABLE_GATE=verified`, so a new alpha/beta cannot be packaged by
accident. The commit and artifact hashes above remain historical evidence, not
download links.
