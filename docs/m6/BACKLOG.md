# FiiO M6 backlog

Statuses: `TODO`, `IN_PROGRESS`, `SOURCE_VERIFIED` (code read, defect argued from
the source), `HOST_VERIFIED` (build + host test green), `DEVICE_VERIFIED`
(observed on the M6, not inferred from logs), `BLOCKED_EXTERNAL`, `UNSUPPORTED`.

Rule: a source change may be committed with `HOST_VERIFIED`. It is called
`DEVICE_VERIFIED` only with evidence from the device — and a build, a first
frame or a successful ALSA write is not that evidence.

## P0 — device safety, boot, playback, data

| ID | Task | Status | Evidence / next step |
|----|------|--------|----------------------|
| P0-1 | Safe isolated test mode (no production deploy, no production gate change) | `IN_PROGRESS` | Prototype kept in `~/.hermes/cache/scratch/m6-app-wip/`; rejected design: the gate made a `wait`-on-exec'd-child mistake twice and the harness churned. Restart with a **hosted** smoke test instead of touching the native gate. See BLOCKED_TASKS.md. |
| P0-2 | 24-hour playback soak | `BLOCKED_EXTERNAL` | Needs P0-1 or a production deploy; neither available yet. |
| P0-3 | Deploy transaction / boot guard on the device | `BLOCKED_EXTERNAL` | Committed (`516d0f7`, `2f5a030`, `b0f2574`, `1de1a2e`) and host-tested only; never installed. |
| P0-4 | All 42 codecs must be installed | `DEVICE_VERIFIED (files)` / `BLOCKED (playback)` | `/opt/gabagool/codecs/` held **one** file, `mpa.codec`: every format but MP3 had no decoder, and no script copies codecs there. All 42 from the ARM build are now in place (old folder kept as `codecs.bak-one`); every codec loads under the player's own musl loader (`/data/local/br/lib/libc.so --list <codec>` => `libc.so => …`), and md5 of flac/aac/opus/vorbis/wav/alac/aiff/au match the host byte for byte. Playback of FLAC/Ogg/AAC/WAV is still **unverified**: the hosted host channel `/run/m6-lcd` does not exist under Android (`/run` missing, no `mkfifo`), so no file can be selected without a screen, and `volume: 0` in `.gabagoolos-m6/config.cfg` would mute it anyway. Needs one run with a screen. |
| P0-5 | SCSC firmware panic reboots the device under adb | `BLOCKED_EXTERNAL` | Boot `ad295bf3` → `56ed1e9a` with `print_panic_code: SCSC_PANIC_ORIGIN_FW`, `mxman_start: fw_init() failed` (−11), and `init: Service 'slog_panic' … exited with status 255`; the trigger coincided with `dd` of `/dev/graphics/fb0` from the player's session. This is vendor Wi-Fi/BT firmware, not player code, and the device came back with a clean boot and the fail-closed autostart flag honoured. Do not read `fb0` while a test is running; use the player's own `shot` channel instead (Linux mode only). |
| P0-6 | Display present fatal on a missing fence (`fence 0` is "no fence") | `DEVICE_VERIFIED` | Three M6 runs, three symptoms: `M6 display present: No such file or directory` (fence −1), `M6 WIN_CONFIG: Bad file descriptor` (frame 191), and `M6 retire unexpected fd=0 name=/dev/null` + `M6 display present: Resource busy` (frame 116). The last pins it: the config ioctl returns **0** to mean "no fence", 0 is a live fd in the player (inherited /dev/null), `>= 0` accepted it, `retire()` refused it as "not a sync_fence" and every following present returned EBUSY. `m6_display.c` now treats 0 and −1 alike, and a WIN_CONFIG failure returns 0 (not −1) because `lcd-m6.c` exits on any negative return — a dead panel must not end playback; the *open* failure still exits. Committed `043c229`. Device run with the fix: `M6_PRESENT frames=200`, **zero** `retire`/`WIN_CONFIG` lines, RSS 10 520 kB, VmHWM 11 168 kB, 4 threads, 17 fds, PCM playing, process alive 4+ min and still responsive to adb. Not proof of 24 h stability: the device rebooted ~4 min in from an unrelated SCSC (Wi-Fi/BT) firmware panic, observed after `dd` of `/dev/graphics/fb0`, which the crash also killed. |

## P1 — correctness, memory safety, UI

| ID | Task | Status | Evidence / next step |
|----|------|--------|----------------------|
| P1-1 | `read_vorbis_tags()`: a comment longer than the current Ogg page must not abort the read | `HOST_VERIFIED` | Fixed in `9fb871a`. Defect: `len > file.packet_remaining` measured a comment against one page while `ogg_file_read()` continues across pages, so any multi-page comment (long TITLE, large `METADATA_BLOCK_PICTURE`) dropped the whole tag set. Proof: `run-vorbis-cross-page-test.sh` — real ffmpeg/libvorbis file, comment packet split over 4 pages; with the old guard the test fails at `read_vorbis_tags(...) > 0` (0 tags), with the fix it reads the 255-byte-capped title. Fixture generator has a byte-for-byte self-check. M6 build `757dc0c6…`. Device: `NOT_TESTED`. |
| P1-2 | FLAC PICTURE tests must write the declared byte count and use real JPEG/PNG | `HOST_VERIFIED` | `244827f`: `ogg_picture_fixture.py` builds a real Ogg file from an encoder's stream with a real JPEG as the picture block, every field big-endian and the size field at its real offset, spanning pages. Three cases: a small cover starting two bytes into a base64 group, a 48 KiB cover (must be announced), and a block declaring 999 999 999 bytes (must not). `flac_meta_test.c` covers the FLAC-side block walk. Device: `NOT_TESTED`. |
| P1-3 | Base64 album-art offset for every decoded offset mod 3 | `NOT_A_DEFECT` | Supersedes the earlier `SOURCE_VERIFIED` claim, which was wrong. `vorbis.c` names a group boundary, and that is what the consumers need: `sloppy_art.c` decodes from 64 letters *before* `albumart.pos` and scans the output for the JPEG/PNG signature (`stb_ogg_picture()`), so a picture starting 1-2 bytes into a group is found anyway. Proven end to end in `run-vorbis-cross-page-test.sh`: the fixture's cover is trimmed to start 2 bytes into a group, and decoding from `albumart.pos` yields the JPEG signature at +0. `albumart.size` used to cover the tags after the picture — that part was real and is fixed in `244827f`. |
| P1-4 | Ogg page framing for METADATA_BLOCK_PICTURE and long tags | `HOST_VERIFIED` | `7671fbd`: parsing is bounded by the real file size (segment-table skip, read skip, comment count, comment length); a 0x7fffffff length and a file truncated mid-packet both yield zero tags instead of reads past EOF. Device: `NOT_TESTED`. |
| P1-5 | Ogg structural validation (version, serial, sequence, continuation flag consistency) | `TODO` | Cheap checks, no CRC: full-page CRC would defeat the current skipping of large comment payloads. Untested idea — no fixture yet proves a structural failure is caught. |
| P1-6 | `art_step()` wait loop (2 s cap on the UI loop when the cover thread is missing) | `NOT_A_DEFECT` | `make_album()` calls `stb_start()` itself and leaves `AJ_STB` before returning, so the loop's body never runs; with the thread present the call returns early. Left in place: removing it would change nothing observable, and it is the guard if `make_album()` ever becomes asynchronous. |
| P1-7 | Vorbis album-art position rounded up to a base64 group | `NOT_A_DEFECT (for the shipped paths)` | `vorbis.c` stores `base64_encoded_size(pos+4)`, which can start 1-2 chars into a group and `base64_decode()` then loses the leading bytes — reproduced on the host (30 of 32 bytes). Both real consumers compensate: `sloppy_art.c` backs up `STB_OGG_BACK` bytes and finds the JPEG/PNG signature, and the stdlib path goes through `stb_b64_decode()`. Fixing `vorbis.c` would change a shared file for a case no shipped path observes. Revisit only with a device repro of a corrupted Ogg cover. |
| P1-8 | Remaining blocking waits on the UI thread for cover art (incl. the 2 s cap) | `TODO` | `4a29af13` bounds the wait at 2 s; the wait itself still exists. Needs a design that never sleeps on the UI thread. |
| P1-9 | Bound peak memory when decoding covers | `HOST_VERIFIED` (the bound) | The *overflow* claims did not hold: `stb_fit565()` multiplies after narrowing and `make_album()` casts to `size_t` first; callers reject `w*h > 4e6` before decoding. But the *bound* did not hold either, and that was the real defect — scaling by the short side left the long side free, so a 16666x240 cover asked for 7.6 MB to draw 240 px. `f7c3183` fits inside `fit x fit`: the same cover now requests 1440 bytes, and `run-art-alloc-test.sh` checks every size from 1x1 to 30000x30000 plus two extreme aspects stays within `fit*fit*2`, and that a refused `malloc` returns NULL with the caller's dimensions untouched. Still open: a cover is read whole up to `STB_FILE_MAX` (8 MiB) — capping that is a separate question. Device: `NOT_TESTED`. |
| P1-10 | Art worker lifetime, join and cleanup | `HOST_VERIFIED` | Real and fixed (`e952138`): when a picture worker finished but nobody polled it, `sl_pic_start()` freed the pixels and reset the state without joining, so the thread's stack was never released. glibc reuses the `pthread_t`, so the thread count stays at 1 and 40 iterations show nothing — over 1500 the old code takes RSS from 2.7 MB to 21 MB. `run-pic-reuse-test.sh` drives the real start/poll pair; RED on the old code, flat now. Also removed the `abandoned` field, which was never set. Still open: no cancel path at all — `sloppy_files.inc` refuses a second start with `SL_PIC_BUSY` rather than cancelling the first, so leaving the screen mid-decode means waiting it out (bounded by the 12 Mpx / memory gate). |

| P1-11 | Shutdown/reboot handoff without a busy loop | `TODO` | Capless player exits 80/81 → supervisor → power; needs a device run. |

## P2 — functionality, UX, documentation

| ID | Task | Status | Evidence / next step |
|----|------|--------|----------------------|
| P2-1 | Functional matrix covering every screen/menu/setting | `IN_PROGRESS` | `FUNCTIONAL_MATRIX.md` is the base; most rows are `NOT_TESTED`. |
| P2-2 | UI test harness (simulator + safe device mode) | `TODO` | Depends on P0-1. |
| P2-3 | Docs: split HOST_VERIFIED / DEVICE_VERIFIED, drop "every commit needs a device run" | `IN_PROGRESS` | This file and PROGRESS.md updated; other docs listed in BLOCKED_TASKS.md. |

## P3 — optional

| ID | Task | Status |
|----|------|--------|
| P3-1 | Compiler flags: LTO, dead-code elimination, NEON | `TODO` — only with measurements |
| P3-2 | Scroll/frame pacing tuning | `TODO` — needs baseline numbers |
