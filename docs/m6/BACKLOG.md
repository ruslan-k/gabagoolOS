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

## P1 — correctness, memory safety, UI

| ID | Task | Status | Evidence / next step |
|----|------|--------|----------------------|
| P1-1 | `read_vorbis_tags()`: a comment longer than the current Ogg page must not abort the read | `HOST_VERIFIED` | Fixed in `9fb871a`. Defect: `len > file.packet_remaining` measured a comment against one page while `ogg_file_read()` continues across pages, so any multi-page comment (long TITLE, large `METADATA_BLOCK_PICTURE`) dropped the whole tag set. Proof: `run-vorbis-cross-page-test.sh` — real ffmpeg/libvorbis file, comment packet split over 4 pages; with the old guard the test fails at `read_vorbis_tags(...) > 0` (0 tags), with the fix it reads the 255-byte-capped title. Fixture generator has a byte-for-byte self-check. M6 build `757dc0c6…`. Device: `NOT_TESTED`. |
| P1-2 | FLAC PICTURE tests must write the declared byte count and use real JPEG/PNG | `TODO` | Current `flac_meta_test.c` expects no art for an oversized cover (proven on host); still needs real files with ordinary and large covers. |
| P1-3 | Base64 album-art offset for every decoded offset mod 3 | `SOURCE_VERIFIED` | Defect proven: `vorbis.c` points the reader at `base64_encoded_size(pos+4)` (a group boundary), so a cover starting mid-group is read shifted by 1–2 bytes. Fix needs a partial-group mode in `jpeg_load.c`'s `base64_decode()`; end-to-end decode test required before commit. |
| P1-4 | Ogg page framing for METADATA_BLOCK_PICTURE and long tags | `HOST_VERIFIED` | `7671fbd`: parsing is bounded by the real file size (segment-table skip, read skip, comment count, comment length); a 0x7fffffff length and a file truncated mid-packet both yield zero tags instead of reads past EOF. Device: `NOT_TESTED`. |
| P1-5 | Ogg structural validation (version, serial, sequence, continuation flag consistency) | `TODO` | Cheap checks, no CRC: full-page CRC would defeat the current skipping of large comment payloads. Untested idea — no fixture yet proves a structural failure is caught. |
| P1-5 | Remaining blocking waits on the UI thread for cover art (incl. the 2 s cap) | `TODO` | `4a29af13` bounds the wait at 2 s; the wait itself still exists. Needs a design that never sleeps on the UI thread. |
| P1-6 | Bound peak memory when decoding covers | `TODO` | Check size arithmetic, `malloc` failures, oversized images against `id3->path` (512 B). |
| P1-7 | Art worker lifetime, cancellation, join, sync, cleanup | `TODO` | `find_join()` fixed one case (`5dab295`); `sl_pic_start()` reuse still unjoined. |
| P1-8 | Shutdown/reboot handoff without a busy loop | `TODO` | Capless player exits 80/81 → supervisor → power; needs a device run. |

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
