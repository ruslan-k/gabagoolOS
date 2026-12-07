# M6 progress / resume checkpoint

### Ogg covers: a length that says bytes exist (`1bf0fd1`)

Found by building the fixture the goal asked for rather than by reading code:
`read_vorbis_tags()` announced a `METADATA_BLOCK_PICTURE` whenever the FLAC
block parsed, and its `albumart.size` was "the rest of the comment" —
`after_block_pos` minus the group-aligned start. Two live consequences: a
picture promising more bytes than it carries was announced, so the decoder read
the tags after it as pixels; and the size covered those tags.

Fixed by checking, before announcing: the picture's length is positive, it does
not exceed what the reader kept (the command is cut at `sizeof(id3->path)`), and
it fits the decoded block past the header. `albumart.size` is the picture's own
length in base64 letters.

The claim in the backlog that the group-aligned start was a defect (`P1-3`)
was **wrong** and is corrected there: the consumer decodes from before the
offset and scans for the signature, and the new test proves it end to end by
placing the JPEG two bytes into a group on purpose.

The limit this leaves, now stated rather than discovered: a cover has to fit
`METADATA_BLOCK_PICTURE=` plus four thirds of its size inside `id3->path` —
about 700 bytes of picture on the M6 (1024), about 350 on the R1 (512).

## Current checkpoint: 2026-12-06, P0 boot handoff

- **VERIFIED** Android rescue now, boot ID `ad295bf3-116c-4b92-abed-8d6e41d63a60`, `sys.boot_completed=1`; USB ADB + `su`. Raw p28 **read-only** dump: 5,242,880 bytes, SHA-256 `9d99f92273bd02e5a09c1748398dbc05889469a02e71860daa3d9d9e0f63123a`. Its `/init` is the 28,112-byte selector, SHA-256 `69b1991e99f150f91f68f4e9396585b5083af2059cb71ccb72f32438dd267ce0`, byte-identical to Android's `/m6-init-selector`. Prior claim that p28 lacked the selector was **wrong**. Android `/init --second-stage` and absent `/m6-cache` are the selector's expected fallback/cleanup, not proof it never ran.
- **VERIFIED** root cause of repeated immediate Android fallbacks: `/cache/compasos/boot-once` was root-owned but mode **0644**. Selector first accepts its exact content, then `private_file()` requires **0600** after remount; failed second check goes directly to Android without persistent selector log or consuming the flag. The default marker was also 0644, so ignored. After changing **only** the one-shot flag to 0600 (no p28 writes), native Linux boot ID `6931fa88-6dd6-4a8e-b9f3-100bcb547fd0` reached SSH via USB forwarding; selector log appended `M6_SELECTOR_FLAG_CONSUMED` / `M6_SELECTOR_LINUX_HANDOFF`. At ~180 s the watchdog returned to Android and log appended `M6_SELECTOR_WATCHDOG_REBOOT`; flag is absent. The secondary boot guard was restored from experimental 600 s to its saved 210 s version (MD5 `4ffddea35ddac877d5e3776243f45d57`).
- **BLOCKED** player auto-start: native `/data/m6-deploy/prod` is absent. Gate correctly logged `held: no matching committed triple` through uptime 183 s. Do **not** invent a `RESTORED`/`ACCEPTED` session or bypass the gate for production; prod accept is still disabled pending safety review. Current carrier hashes (device `sha256sum` via explicit musl loader): player `fbc43810d4cb7f485d8dc6c52d24aad359b360b10fea1dd6f8ece8f373641248`, launcher `e661581dd15cdae60ef015b47c32fb9f2fb4740ae5fbe5e60f7709719ee1af62`, supervisor `88afa9d481eb2124d47c6116f2b5bddbd848469d424d2e10d4d7b437d99fbc81`. Do not claim the latest marker fix was physically exercised: the gate held throughout this one-shot.
- Independent chatgpt-use review of `d7ddd9d`: the two-stage `exact_file`/`private_file` check explains the 0644 failure. Follow-up review found that direct supervisor launch would bypass the deployment locks and advised **against** it; a bounded, locked direct-launcher test would require isolated test media. BusyBox `grep -E '{64}'` was checked **on the device** and matched; earlier blanket claim that intervals were disabled does not apply to this installed build. Review is not physical validation.
- Follow-up review of `1de1a2e` exposed a **P0 request-file bypass**: prod CLI `accept` was disabled but the watcher still honored a manually created `accept.req`. A sandbox test first demonstrated `DEPLOY_ACCEPTED` with `TOPMODE=prod` set only after test-mode paths were selected. The watcher now also rejects prod acceptance; focused RED→GREEN and full host suite **75/75** pass. The changed deploy script is **not installed or production-tested**; prod remains NO-GO. Reviewed bootstrap route is the existing `recover()` with an independently verified old triple, never a fabricated terminal state; trust in the current triple is not established.
- Review of pushed `516d0f7` found no additional P0/P1 flaw in that narrow accept fix (**GO for source, NO-GO production**). Independently, `m6-boot-guard.sh` would accept an **empty/corrupt** `/run/m6-boot-accepted` on mere existence. A new host test failed before the fix and passed after requiring the exact value; full suite **76/76** pass. This guard change is **source-only**, not installed or physically tested. Do not equate it with selector watchdog acceptance or change the default marker.
- Review of `2f5a030` confirmed the narrow fix but named two P1 gaps: a stale `/etc/m6-boot-accepted` surviving a crash can still satisfy the guard, and a failed `rm -f /etc/m6-gabagool-default` still reboots. The guard now keys off the **per-boot `/.m6-gabagool-ready`** that the selector already validates, so old markers from a previous boot cannot accept. Three RED→GREEN guard tests plus the full suite (**75/75** in 49.195 s) pass. The `rm`-failure path is still open and blocks production; the guard remains **source-only**, not installed.
- **Next:** keep the default marker at 0644 (ignored) until a trusted, hash-verified persistent triple session and real player proof exist. Exercise the player only in a bounded one-shot with isolated/read-only test media, exact-process cleanup and device evidence; then independently review the safe production bootstrap/rollback path. Physical screen/audio, UI latency, power, Wi-Fi/BT and 24 h run remain **NOT_TESTED** in the current boot. Do not touch p28/kernel/bootloader/recovery or user media. Preserve unrelated dirty `apps/sloppy/sloppy.c` changes.

Older entries below are historical snapshots, not current device state.

**Stage:** P0 boot/deploy safety, not complete. Branch `sync/1.2.9-m6`, active worktree `/home/ruslan/m6-build/gabagoolos/port-active`; do not touch the other dirty worktrees. Git author/committer `Ruslan K. <ruslan-k@users.noreply.github.com>`.

## Verified 2026-12-06

- Native M6 USB serial `0000048df47627d4`, boot ID `bd67f010-4a1d-4811-a45d-2e9340135a83`, SSH via pinned USB forward `127.0.0.1:32222 → :2222`. `/run` is **tmpfs**; `/` is ext4 `/dev/mmcblk0p43`; `/data` is on the root filesystem. Use the proven pinned key/known-hosts; do not expose wireless credentials or user media.
- Installed player `/data/local/br/opt/gabagool/rockbox.m6` SHA `a376a8860235f97d2708304ea67244a5509ce1a155bb9117715b0818fca01e8f`, PID 30814 (recheck), supervisor `/etc/m6-gabagool.sh` SHA `06ed6338a2666d0be8eb815f4f664d710e467273ec4856b8a8d80e74ecbb1c1e`, launcher `/usr/sbin/m6-gaba-launch` SHA `e661581dd15cdae60ef015b47c32fb9f2fb4740ae5fbe5e60f7709719ee1af62` (old). New player's software logs reported DECON first frame; physical UI/audio and exit-80/81 were **not** verified. Old supervisor does not handle 80/81: the power menu must NOT be treated as working.
- Installed but **not executed by this boot**: `inittab` `::respawn:/etc/m6-brain.sh`; brain SHA `ae8af5132516cd2283ba8a544984ec9a5e709ed74e63526e24e067a3ad1b2d09`, gate SHA `0f6a8f7f9f17855dab08e122968bb2e251f056248262c12a2077f5390ce9e768`, saved old supervisor SHA `06ed6338…`. Backup `/data/m6-bootstrap-backup-1796549538/` includes previous inittab and supervisor. **Neither reboot nor physical poweroff is a GO.** There is no proven remote power-on after off.
- Independent chatgpt-use review of `2a0e930` found P0: ordinary gate yield caused false permanent `SUPER_HOLD`; brain restored a single supervisor outside deployment locks/hashes; `/run` session lost on reboot. The previously claimed LKG auto-update after 60 s never existed. `04882950c941a89356752807dc1328cd720ae526` removes unsynchronized restore and false accounting, makes gate wait inside one process with nonblocking DEPLOY/EXEC locks, and counts only four actual quick exits in 600 s. Host 53/53 tests + shell syntax passed; behavioral test runs real brain and gate with flock. Device `/run`-isolated drill verified `DRILL_BUSY_HELD → DRILL_UNFINISHED_HELD → DRILL_RELEASED_AND_STARTED`; live trio and boot ID unchanged. **This fix is pushed but NOT installed in `/etc`**. Follow-up review request `m6-brain-gate-review-0488295-20261206` submitted; check status/resume.
- The player shutdown change in `05aef73` bypasses cooperative waits under `FIIO_M6_LINUX`. It is installed as `a376a886…`, but no actual shutdown was attempted; claims of a proven root cause for the old spinner are stronger than current evidence. New idle sample: process ~14.3% of one core over 20 s, 4 threads, RSS ~11 MB; UI thread 1,192 ms CPU / 2,001 voluntary switches, second thread 793 ms / 2,018. Aggregate `/proc/stat` gave impossible deltas and must not be used for CPU totals here.


## Session 2026-12-06 (later)

- **Fixed a proven deploy defect:** `want_of()` used `grep -E` with `{64}`; BusyBox grep has `interval expressions` disabled, so the manifest never matched and every restore failed. Now `awk`.
- **Second proven defect:** `install_new` re-staged unconditionally, overwriting a verify-proven tree with old bytes right before `commit_staged`. Staging is now skipped when `live_ok` passes.
- Journal writes now fail loudly instead of dying in a subshell; `make_stop`/terminal recovery use `durable`; `accept` is refused in `prod` (it proves hashes, not a launch) and `DEPLOY_LOCK` is per-mode so an inherited variable cannot redirect it.
- Supervisor now honours `DEPLOY_STOP` while the player runs (TERM to the exact launcher, hold instead of power), and clears ready markers; gate verifies `sha256sum` exit status.
- Host suite **71/71 OK** (`python3 -m unittest discover -s utils/m6-native/tests -p 'test_*.py'`), `sh -n` on all four scripts. Commit `13e05b2`.
- Device: isolated microSD shadow drill on `/run/m6-sd/m6-deploy-shadow-924ba75-p1` → `DEPLOY_INSTALLED → DEPLOY_TIMEOUT → DEPLOY_RESTORED`, `check installed=original`, production triple and boot ID `bd67f010…` unchanged.
- New player built `dfdbc73c86480055979d4a586ac591b46665d4ce186f55b6e9d8761b232369b7` adds the M6 output line in Signal path, driven by the real jack switch (`/sys/class/switch/h2w/state`). **Not installed, not run.**

## Installed 2026-12-06 (supervisor only)

- `/etc/m6-gabagool.sh` now `05c6525c7c146f25e6a790bae39487eba79d4cb4d178d194733a0f7b2a5b5ad2` (repo bytes, `sh -n` OK). Preimage `06ed6338…` saved to `/data/m6-swap-backup/m6-gabagool.sh.62146` with matching SHA-256 before the swap.
- The swap watchdog did **not** arm (shell quoting bug in the helper), so this replacement was verified by hash and syntax only; nothing ran. Live player PID and boot ID unchanged. The new supervisor is used only when the player is next started by the boot path; `DEPLOY_STOP` and exit 80/81 handling are therefore **not** exercised yet.
- Player `dfdbc73c…` (jack line in Signal path) is built but **not installed**.

## Blockers (unchanged)

1. P0 protocol review items: immutable preimages, inherited lock FDs, lifecycle of the installed old supervisor (it ignores exit 80/81 and `DEPLOY_STOP`). A supervised swap needs a guarded path because the old supervisor cannot cooperate.
2. No reboot and no physical poweroff until an independent recovery route is proven; SSH-after-failed-boot is unknown.
3. Physical screen, audio, touch, Wi-Fi/BT remain **NOT_TESTED**; 24 h playback not run.

## Blockers / next steps

1. **P0:** production session and backups/journal are under `/run/m6-session/prod` (tmpfs); after reboot gate could see no unfinished session and launch a mixed triple. Move production state into a verified persistent root directory and check terminal-state hashes before gate starts supervisor; add a test simulating `/run` loss. Also correct `deploy.sh` lock/STOP order: gate holds shared DEPLOY throughout player lifetime, while deployer asks for exclusive DEPLOY before setting STOP; production deployment cannot currently proceed. Initial migration from installed old supervisor (does not honor STOP) needs a separate guarded path. NO-GO production triple until solved.
2. Re-review `0488295`, then atomically replace the *two installed boot scripts* from preimage backups with SHA readback and a tested rollback. This does **not** start the new gate until next boot. Do not change inittab or critical partitions again without independent evidence.
3. After P0 protocol is sound, exercise actual boot only with an independent recovery route and confirmation that SSH/ADB survive; physical poweroff still cannot be trialled without proven power-on. Test PCM START errors, headphone playback, screen/input, UI percentiles, functional matrix and long-run resource/sound stability independently.

**Safety:** no bootloader/kernel/DTB/recovery/p28/raw partition writes; no media/config deletion; never claim physical screen or audio from `M6_PRESENT` alone. `ROADMAP.md` and `FUNCTIONAL_MATRIX.md` remain mostly `NOT_TESTED`.

## Tap channel for the host (2026-12-06)

- `sloppy` now takes `tap <x> <y>` on its command file: the press is queued with `button_queue_post()` and the
  release follows ~40 ms later from the main loop, as the button thread reports a real contact.
- A press and release queued in the same pass is read as nothing (proved on the M6: three taps, no frame, no
  power change). The one-shot press-only form also does nothing.
- **Not verified:** with the press and release in separate passes, a tap on the dark screen still did not wake the
  player in the runs after the reboot; the reason is not yet proven. Do not treat this channel as a working
  "remote finger" until a tap here produces a frame and a `power:` line.
- Two rebuilds lost their move to the device because the installer was still running in the background while the
  next build finished; the running player then no longer matched the expected hash. Always let the install finish
  and check `sha256sum` before rebuilding.

## State after this session (2026-12-06, HEAD 7712bf3)

Device: boot `ec92dfea-291e-4611-a964-234ad8319401`, player `15286fd9…` installed.

Working on hardware now:
- Boot chain (3 reboots in a row, the player came back by itself each time).
- Music: 0 `stream error`, 0 underruns across the runs.
- Dark-screen idle: ~100 → ~43 CPU ticks / 10 s with nothing drawing.
- Screenshot path (`shot` command) gives a real 480x800 PNG of the glass.

Open, proven by experiment:
- **The screen never actually goes dark on this hardware.** In "dark" the PWM brightness stays at 1 (the M6's
  lowest) and `actual_brightness` reads 91; forcing the sysfs value does not change that. What "dark" means
  here is: no redraw, no touch reader, music on.
- Any direct write to the backlight sysfs from the shell puts the frame back on the panel but leaves the player
  in its dark state (no `power:` line, no redraw loop). That is why a plain `tap` after a reboot looked awake:
  the panel was never actually off, only the UI was paused.
- RSS while music plays on the home screen: ~20.8 MB (HWM 23.4 MB) — up from 10.4 MB dark idle; with the same
  build the CPU is ~35 % of a core at 137 MHz with the home screen alive and music playing.

## Incident 2026-12-06 (device left in Android)

- `adb push` of the new player hit `No space left on device` on `/data` (1.2 GB of 2.0 GB used).
  Freed ~180 MB by deleting stale `rockbox.m6.*` diagnostic copies in `opt/gabagool` (md5-recorded, not the player,
  not user data). `/data` now 1.1 GB used, 956 MB free.
- **Mistake:** `inittab` was rewritten for Android mode without first checking that
  `/etc/m6-*.sh` and `/usr/sbin/m6-*` exist there. They do not — Android mode has no GabagoolOS services,
  so the table was wrong and useless. Restored from `/data/local/br/etc/inittab.bak`, md5 `21c8e568…` (matches the
  original).
- After reboot the device came up in **Android 1.0.4** (no `libc.so`, no GabagoolOS rootfs). Recovering needs a
  physical power cycle; the P28 selector defaults to GabagoolOS.
- Player in `opt/gabagool`: `rockbox.m6` = `e421d61f…` (tap probe build), previous working `fbc43810…` kept as
  `rockbox.m6.pre-tapfix`.
- chatgpt-use review of `494c51d` cut the guard back to two lines of policy: the **selector's** `/.m6-gabagool-ready` (already validated as root 0600, exact boot id) is the only acceptance source, and a default that cannot be removed now **parks** instead of rebooting forever. My first attempt at that change was itself buggy — an `&&`-chained assignment left `ready` empty, and the test harness swapped `/etc/` before redirecting `/dev/console`. Both were caught by the tests and reverted before commit; nothing was ever installed. Host suite **75/75**.
- **BLOCKED (next, P0):** no isolated runtime test mode exists, so physical playback has no sanctioned path: the gate needs a committed triple, prod accept is disabled by design, and the supervisor always binds the **real** SD (`mmcblk1p1`), so a loopback image is not sufficient isolation. Needs a bounded `/run`-only smoke mode (loopback vfat, no production markers, exact cleanup) before any further player test. Everything else — UI latency, audio, Wi-Fi/BT, power, 24 h — stays `NOT_TESTED`.
- **Fixed a real M6 defect found by reading the card-root code paths:** `apps/sloppy/sloppy_art.c` defined the off-UI thumbnail finder and its card-root prefix only under `HIBY_R1`. The M6 therefore compiled the *logging stub*, its `find_on_thread()` always returned false, and every "is this thumb already on the card" check ran on the UI thread inside the album walk. Both sites now compile for any non-simulator hosted target, so the M6 gets the background worker back. chatgpt-use corrected an earlier overclaim of mine: no wrong paths, and no false I/O errors — music paths go through Rockbox `file_exists()` with its own pivot, and the stub logs nothing. Verified by cross-compiling with the M6 toolchain, by a full `make` in `m6-arm-active` (binary `7b1e7ca7…`, no new warnings from the file), and by `utils/m6-native/tests/target_guard_check.py`, which fails on the old code and passes on the new. Guard narrowed to M6 scope not required (`!defined(SIMULATOR)` matches the file's own compile condition). **Not on device.**
- **P1 fixed (art miss cache):** a cover decode that failed for a reason the next try could outlive — no memory for the work buffer, cover too big for free RAM, unreadable source, thumbnails that would not write — used to be written to the card as a permanent `.miss`, hiding art for whole albums until their files changed. `make_album()`/`stb_finish()` now cache a miss only when the album really has nothing to show; the policy lives in `apps/sloppy/art_retry.inc` so `apps/sloppy/tests/art_retry_test.c` (via `run-art-retry-test.sh`) pins it: the test fails on the old policy (4 failures) and passes now. Full `make` in `m6-arm-active` → `rockbox.m6` `c24ae7e5…`, no new warnings from the file. **Not on device.**
- **Bounded the UI wait for a cover decode:** without the art thread (the M6 case before the art fix below), the UI made the album and then slept in unbounded `while (aj.state == AJ_STB)` loops. It now waits at most 40 x 50 ms (2 s) and lets a stuck decode finish into a later collect, so a card that stops answering costs the cover, not the interface. Test `apps/sloppy/tests/art_wait_test.c` (`run-art-wait-test.sh`) pins the give-up rule. Full `make` → `rockbox.m6` `a654c011…`. Not on device.
- **Open, needs design (not done):** the Ogg/FLAC-in-comment cover path reads up to 8 MiB into a buffer and then asks stb_image for the decode size before freeing the buffer (8 MiB + decode ~72 MiB on a 962 MiB-zone/M6 with ~11 MiB RSS UI); the memory check uses free RAM, so on the M6 that path can both pass and then fail to allocate. Fix would need an incremental read/refusal; parked with rationale.
- **BLOCKED (next, P0):** no isolated runtime test mode exists, so physical playback has no sanctioned path: the gate needs a committed triple, prod accept is disabled by design, and the supervisor always binds the **real** SD (`mmcblk1p1`), so a loopback image is not sufficient isolation. Needs a bounded `/run`-only smoke mode (loopback vfat, no production markers, exact cleanup) before any further player test. Everything else — UI latency, audio, Wi-Fi/BT, power, 24 h — stays `NOT_TESTED`.
- **Art walk thread attribute follow-up:** the find worker's `pthread_attr_t` was destroyed right after `pthread_create` returned, while that thread was still running with that attribute on its block. Stopped by giving `find_job` the attribute and destroying it in the same place the thread is joined (`find_join()`), so create/join/destroy happen in one order. Full `make` → `rockbox.m6` `a30fd906…`. Source-only; not device-installed.
- **Two P1 memory/UB fixes in the tag parsers (shared by every target, not M6-only):** `flac.c`'s PICTURE parser trusted lengths straight from the file (a truncated or hostile block walked the buffer past what was read) and `strcmp()`'d a MIME string with no terminator; it now bounds-checks every field, compares the MIME by length, honours FLAC's 4-byte padding, and stores the picture only when its length fits the block. `vorbis.c`'s `base64_decode()` checked its table bounds **only under `#ifdef SIMULATOR`**, so on the device a stray byte indexed outside `b64_codes`; the check is now unconditional (and the table is signed, since a negative entry is part of its contract). New host test `apps/sloppy/tests/flac_picture_test.c` (`run-flac-picture-test.sh`, helper regenerated from `flac.c`) fails on the old parser (4 failures) and passes now. Full `make` → `rockbox.m6` `3e2abfde…` with **no new warning**; host suite 75/75. **Not on device**; a FLAC/Ogg album with a large or odd cover is the real test.
- **Review follow-up on `74d1de1` (chatgpt-use):** three real points, all fixed. (1) The FLAC parser added a 4-byte MIME padding that FLAC does not define — the reader was already right, the fix now just bounds by subtraction and stores no padding. (2) The picture size was compared against the *remaining* block length instead of the block length before the read, so a legitimate cover at the end of a large metadata block could be dropped; `block_size` is now taken first and the whole picture must fit it. (3) `vorbis.c` called the parser and ignored `false`; a broken block now leaves `has_embedded_albumart` alone, plus the base64 accumulator is `unsigned` and reset per group (a signed `val << 6` is UB), with a bounds check that no longer depends on the simulator. New host test `base64_decode_test.c` (`run-base64-test.sh`) fails 2/6 on the old decoder and passes now. Full `make` → `rockbox.m6` `4ccd7971…`, no new warnings; 75/75 host tests. Not on device.
- **Deviation to review:** `flac.c` no longer NUL-terminates the read buffer (`buf[buf_size-1] = '\0'`); the parser works on `bytes_read` only and a read failure now closes the block instead of parsing stale bytes. A `buf_size == 0` read was previously an overflow by one; it is now skipped.
- **Second review round on the FLAC parser (chatgpt-use, `0134fb0`):** (1) a PICTURE we cannot parse no longer fails the whole track — `parse_flac_album_art()` returning false now costs the cover only, and the block walk continues; (2) STREAMINFO must be exactly 34 bytes (the only size the spec allows) before its fields are read; (3) the album art type is committed to `id3` only when the picture is actually usable (local `pic_type`), and a declared size of 0 is not a cover; (4) the PICTURE branch now also builds in the host test (`|| defined(SIMULATOR)`), which is what let `flac_meta_test.c` exercise the real `get_flac_metadata()`; (5) `vorbis.c` comment lengths are validated against the packet and `comment_size` is `int64_t` (no signed overflow from a file-supplied length). **Rejected with evidence:** the reviewer proposed fetching a cover's size field with `lseek/read` when the block is larger than the read buffer; tried, and the value read back did not match the file (test printed `sz=0` for a declared 1012), so the shortcut was dropped. A cover larger than `sizeof(id3->path)` now simply has no art — never a wrong offset. New host test `apps/sloppy/tests/flac_meta_test.c` (`run-flac-meta-test.sh`) covers: broken PICTURE between good blocks (track still parses), 10-byte STREAMINFO (refused), oversized cover (no art). Full `make` → `rockbox.m6` `381b327b…` (11 422 920 B), no warnings from the touched files; all four parser host tests + 75/75 unit suite pass. **Not on device.**

## 2026-12-07 — host fuzzing restored, soak running, two review fixes

**State:** branch `sync/1.2.9-m6` at `aa6a0db`, pushed.

### Fuzzing result (the first thing this project fuzzed)

1080 mutants across nine seeds — three m4a plus FLAC, Ogg, WAV and the
cross-page / malformed Vorbis files — then 640 more across wavpack, mp3,
vorbis, aac, tta, aiff, au and asf. **One real defect, now fixed in `08fc424`,
and otherwise nothing.**

`wave.c` `parse_list_chunk` walked a LIST/INFO block with only `bp < endp` for
a bound, then read an 8-byte chunk header: `SEGV in get_long_le`
(metadata_common.c:164). The lengths come out of the file, so a truncated WAV —
exactly what a card loses on a pulled cable — crashed the reader. On the
release build that is a silent SIGSEGV in the player. Two bounds added: the
walk needs a full header present, and the length passed to `convert_utf8` is
clamped to the buffer, because `convert_utf8` reads `datasize` bytes unchecked.

**Not covered, and this is not a safety claim:** ape, mpc, adx, dsd, mod, sid,
spc, vgm, nsf, gbs, kss, ay, midi, smaf, oma, rm, sgc, vox, vtx, a52. ffmpeg
here cannot produce them; fuzzing them needs samples from elsewhere.
### Device
Soak on `043c229` (the fence-0 fix) still running at the time of writing:
68 samples, 34 minutes, **RSS 10 520 kB in every sample**, VmHWM 11 156 kB,
4 threads, 16 fds, state `S (sleeping)`, zero `retire`/`WIN_CONFIG` lines.
Not 24 h yet — that figure is the only one that will count as endurance.

The device rebooted once during the previous session from
`SCSC_PANIC_ORIGIN_FW` (vendor Wi-Fi/BT firmware, `mxman_start: fw_init()
failed -11`), triggered while `dd` read `/dev/graphics/fb0`. It came back
clean and the fail-closed autostart flag was honoured. Do not read fb0 while
a test runs; the player's own `shot` channel is the supported way and it only
exists in native Linux mode.

### Defects closed by independent review
1. `966ba27` was **wrong and is reverted**. `sl_card_sync()` was gated on
   `log_unsynced`, but `sl_log_sync()` runs first in the same watchdog loop and
   clears that flag, so the card sync would have almost never fired. The flag
   also only described log lines, while the call covers settings, thumbnails,
   history and playlists.
2. `m6_display_close()` had the same fence-0 bug as the present path:
   `off.fence>=0` passed 0 and `close()`d it, closing stdin. The rule now lives
   in one helper, `fence_take()`.

### Host testing
`run-meta-fuzz.sh` could not run on Linux at all — clang, `afconvert`, and a
configure that wants SDL2, with the failure hidden behind `|| true`. It now
uses `$CC` and ffmpeg and reports a configure failure instead of hiding it.

`fuzz-meta-linux.sh` is the recipe that works here: stub `sdl2-config`, copy
the `tag_table` files configure forgets, pull the ASan/UBSan `.so` from the
RPMs (this image ships a **broken linker script** at
`/usr/lib/gcc/.../libasan.so` pointing at a missing `/usr/lib64/libasan.so.8.0.0`),
and link against a tree the script builds. No rpm-ostree layer, no reboot.

Fuzzing so far: 180 mutants of three m4a seeds, then 200 mutants over
FLAC/Ogg/WAV and the cross-page Vorbis files, plus 60 more across five seeds —
**no AddressSanitizer or UBSan report**.

### Open
- Playback of FLAC/Ogg/AAC on the device is still unverified: no screen is
  reachable from adb under Android (`/run` absent, no `mkfifo`) and the config
  has `volume: 0`. Proposed proof without a screen: a test playlist, then
  `flac.codec` in `/proc/$pid/maps`, an `lc_open` log line, and `hw_ptr`
  advancing at ~44 100 frames/s.
- `fence == 0` is accepted as "no fence", so a genuinely failed fence is not
  distinguishable. `SYNC_IOC_FENCE_INFO` is the stronger discriminator; not done.
- 24 h soak not reached.
