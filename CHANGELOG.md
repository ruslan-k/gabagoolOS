# Changelog

Releases are not published yet; this fork builds on upstream GabagoolOS
v1.2.9 and migrates upstream v1.5 in feature groups. Version scheme for
future releases: `v1.5-m6-alpha.N`, `-beta.N`, `-rc.N`, then `v1.5-m6.1`.

## Unreleased - sync/1.2.9-m6

### Added
- Power profiler (`utils/m6-hosted/power-profile.sh`) and POWER_PROFILE.md.
- Soak monitor: atomic lock, CPU from the kernel's CLK_TCK, `hw_ptr` as the
  progress signal, battery and thermal aborts.
- Install preflight (`utils/m6-native/m6-install-preflight.sh`), read-only and
  fail-closed, with host tests.
- Test verb `meta <path>`: tags of one file, through the scan's own reader.
- UPDATE, RECOVERY, SECURITY, CONTRIBUTING, BUILD, COMPATIBILITY and
  TROUBLESHOOTING documents; FiiO M6 README with credits.

### Changed
- Original release year from upstream 1.5: ID3 TDOR/TORY/TOR, MP4
  `originaldate`, tagcache tag `tag_origyear` (magic `0x54434811`; existing
  databases rebuild once).
- Playback starts at half a second of buffered audio, as upstream 1.5.
- Network fetches follow eight redirects, as upstream 1.5.
- Art tests skip explicitly when the saved compile flags are missing instead
  of failing in a flag scraper.

### Fixed
- The R1 software updater can no longer be built into the M6 target; a
  regression test guards the routing and the artifact strings.
