# Compatibility

## Device

| | |
|---|---|
| Model | FiiO M6 (`ro.product.model` = `FiiO M6`, board `smdk7270`) |
| SoC | Exynos 7270, ARMv8-A in AArch32 |
| Stock requirement | root and ADB, unchanged p28 boot partition |
| Card | FAT32, mounted by the launcher at `/data/mnt/sd_0` |

No other model is supported or tested. The same source still builds for the
original R1 target carried over from upstream, but this fork targets the FiiO M6
and every piece of test evidence here is M6 only.

## Verified on the M6

- Library scan and playback start for MP3, FLAC, WAV, AAC, Ogg Vorbis, Opus
  and ALAC (track identity, PCM `RUNNING`, advancing `hw_ptr`).
- Transport verbs: `play`, `pause`, `resume`, `seek`, `stop`, plus `status`,
  `shot`, `tap`, `meta`.
- Candidate sandbox: session lock, read-only root, deployment hash check,
  verdict line in `/data/m6-candidate-session.log`.
- Original release year from ID3 `TDOR` and MP4 `originaldate`.
- Soak monitor with battery/thermal aborts (host tests + device smoke).
- Install preflight (read-only, all checks pass on a prepared unit).

## Not verified

- **Analog audio**: silence at the jack despite a running digital path
  (`BLOCKED_EXTERNAL`, see [KNOWN_ISSUES.md](KNOWN_ISSUES.md)).
- Install on a second stock unit (`BLOCKED_EXTERNAL`: needs another device).
- 24 h playback soak; battery rundown; suspend/resume.
- Wi-Fi, Bluetooth and the music-server features on this port.

Absence of a test is not a claim of support.
