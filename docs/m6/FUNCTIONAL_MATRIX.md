# FiiO M6 functional matrix

Status vocabulary: **VERIFIED**, **FAILED**, **BLOCKED**, **NOT_TESTED**, **UNSUPPORTED**.
This file predates the split and means by **VERIFIED** what [TEST_RESULTS.md](TEST_RESULTS.md) calls **DEVICE_VERIFIED** — evidence on the M6. Work that only passed on the host is not marked VERIFIED here; it is recorded in TEST_RESULTS and in [BACKLOG.md](BACKLOG.md). A row from static source is an inventory lead, **not** proof it works on M6. Evidence in [TEST_RESULTS.md](TEST_RESULTS.md), [PERFORMANCE.md](PERFORMANCE.md) and the linked code. Source snapshot: `sync/1.2.9-m6` at `6cc9aab`; the inventory is provisional until runtime traversal of dynamic pages and dialogs.

## Hardware and user journeys

### Audio

- **DEVICE_PLAYBACK_VERIFIED (digital), ANALOG SILENT** - MP3, FLAC, WAV,
  AAC/M4A, Ogg Vorbis, Opus and ALAC all start on the M6 from the synthetic
  card: track identity, PCM `RUNNING` and an advancing `hw_ptr`. Nothing is
  heard at the jack, which is the open P0 (`BLOCKED_EXTERNAL`): PCM, mute
  register, volume registers and mixer routing have been excluded; the
  remaining difference needs a codec register dump from stock Android.
  Earlier note, kept as history: the owner reported hearing MP3 on 2026-12-05,
  before the current route was pinned down; that is not a fresh result.
- **HOST_VERIFIED** - on a freshly generated card, six files (MP3, FLAC, WAV,
  AAC/M4A, Vorbis, Opus) each advance from 0 to the end of their file
  (`tests/run-sim-playback-test.sh`; 6/6 `PLAYED`). This is simulator evidence
  for the decoder path, not device audio.
- **DEVICE_VERIFIED** - transport verbs over the test channel: `play`, `pause`,
  `resume`, `seek`, `stop` (5/5 burst), plus `status`, `shot`, `tap`, `meta`.
- **DEVICE_VERIFIED** - file tags through the scan's own reader: `meta` on a
  TDOR 1991-05-02 file logs `origyear=1991`.
- **HOST_VERIFIED** - a 15-minute monitored run in the simulator: 7 tracks in a
  queue, position sampled every 5 s, RSS/threads/CPU from `/proc`
  (`tests/sim-soak.sh`).
- **NOT_TESTED** - 48 kHz / rate change.
- **NOT_TESTED** - line out, DAC gain and the analog route beyond "silent".
- **HOST_VERIFIED** - transport on a freshly generated card: play, pause,
  resume, seek, next/prev over a six-track queue, shuffle and repeat cycles
  (13/13, `tests/run-sim-transport-test.sh`). The device transport above stays
  `DEVICE_VERIFIED`; this only proves the same verbs on the simulator.
- **NOT_TESTED** - gapless, crossfade.
- **NOT_TESTED** - equalizer, DSP, tone and presets.

### Media

- **DEVICE_VERIFIED** - microSD scan writes the library database; it rebuilt
  itself once after the tagcache magic moved to `0x54434811`.
- **NOT_TESTED** - internal paths, file manager read/write/rename/delete,
  database recovery after corruption.
- **DEVICE_VERIFIED (tags), NOT_TESTED (art on device)** - tags come from the
  same reader the scan uses (`meta` verb). The art parsers are host-tested:
  FLAC PICTURE on an ffmpeg file, Ogg version byte, base64 offsets, stb_image
  on 1774 damaged inputs under ASan (`d93b898`). On-device cache, scrolling and
  eviction are not tested.
- **NOT_TESTED** - artist/album/song sorting and search.
- **NOT_TESTED** - playlists, favorites, history.
- **HOST_VERIFIED** - queue beyond one track: a six-track generated queue and
  next/prev are exercised by `tests/run-sim-transport-test.sh`; device queue
  replacement is still not covered.
- **NOT_TESTED** - audiobooks, podcasts, music servers.

### Connectivity

- **NOT_TESTED** — Wi-Fi scan/join/forget/persist/reconnect/DHCP.
- **NOT_TESTED** — Bluetooth scan/pair/reconnect/A2DP.
- **NOT_TESTED** — Remote, AirPlay, radio/scrobble where available.
- **NOT_TESTED** — USB attach/detach, storage mode and safe card handling.
- **NOT_TESTED** — Software update without touching critical slots.

### System / UX

- **NOT_TESTED** — Physical buttons, touch, gestures, lock.
- **NOT_TESTED** — Screen sleep, dim/wake and brightness.
- **NOT_TESTED** — Battery percent, charging, low-battery shutdown.
- **HOST_VERIFIED** (was FAILED on the old installed build) — Shutdown no longer spins: `power_off()` is `sync(); _exit(80)` and `system_reboot()` is `backlight_hw_off(); sync(); _exit(81)` in `system-fiio-m6.c`, both handing off to the root supervisor outside the PID namespace. The `while(1)` that burned 99.8% of a core is now reachable only after `system_exception_wait()`, i.e. after a fatal signal that needs the screen left up. `utils/m6-native/tests/test_shutdown.py` 12/12. Physical shutdown on the device is still **NOT_TESTED**.
- **NOT_TESTED** — Reboot, cold start, early-boot guards, and recovery after physical poweroff.
- **VERIFIED** — Root-owned 0600 one-shot Linux handoff from p28 selector (boot `6931fa88…`), auto-return to Android after ~180 s, and consumed flag; this does **not** verify player autostart, full reboot/cold start, audio or screen.
- **BLOCKED** — Current player autostart: missing persistent `/data/m6-deploy/prod` manifest; gate fails closed on physical M6. See [TEST_RESULTS.md](TEST_RESULTS.md).
- **NOT_TESTED** — Settings persist after reboot.
- **NOT_TESTED** — Theme, language, layouts, lock/Now Playing.
- **NOT_TESTED** — UI input-to-present p50/p95/p99, stalls.
- **NOT_TESTED** — Memory/fd/thread cycles and 24-hour playback.

## Static Settings hub and nested hubs

These are the actual `set_entry` constructors for Settings, Customization and Library; the UI may conditionally hide an entry. Each requires a physical action/result check.

| Hub | Row | Status | Source |
|---|---|---|---|
| `set_entries` | Bluetooth | NOT_TESTED | `sloppy_settings.inc:817` |
| `set_entries` | Wi-Fi | NOT_TESTED | `sloppy_settings.inc:818` |
| `set_entries` | Scrobbling | NOT_TESTED | `sloppy_settings.inc:819` |
| `set_entries` | Music servers | NOT_TESTED | `sloppy_settings.inc:820` |
| `set_entries` | Playback | NOT_TESTED | `sloppy_settings.inc:821` |
| `set_entries` | Sound | NOT_TESTED | `sloppy_settings.inc:822` |
| `set_entries` | Sound effects | NOT_TESTED | `sloppy_settings.inc:823` |
| `set_entries` | Customization | NOT_TESTED | `sloppy_settings.inc:824` |
| `set_entries` | Screen sleep | NOT_TESTED | `sloppy_settings.inc:825` |
| `set_entries` | Buttons | NOT_TESTED | `sloppy_settings.inc:826` |
| `set_entries` | Notification Center | NOT_TESTED | `sloppy_settings.inc:827` |
| `set_entries` | Time and power | NOT_TESTED | `sloppy_settings.inc:828` |
| `set_entries` | Library | NOT_TESTED | `sloppy_settings.inc:829` |
| `set_entries` | Software update | NOT_TESTED | `sloppy_settings.inc:830` |
| `set_entries` | Advanced | NOT_TESTED | `sloppy_settings.inc:831` |
| `set_custom_entries` | Theme | NOT_TESTED | `sloppy_settings.inc:856` |
| `set_custom_entries` | Accent color | NOT_TESTED | `sloppy_settings.inc:857` |
| `set_custom_entries` | Home layout | NOT_TESTED | `sloppy_settings.inc:858` |
| `set_custom_entries` | Settings layout | NOT_TESTED | `sloppy_settings.inc:859` |
| `set_custom_entries` | Settings icon | NOT_TESTED | `sloppy_settings.inc:860` |
| `set_custom_entries` | USB mode screen | NOT_TESTED | `sloppy_settings.inc:861` |
| `set_custom_entries` | Home wallpaper | NOT_TESTED | `sloppy_settings.inc:862` |
| `set_custom_entries` | Lock wallpaper | NOT_TESTED | `sloppy_settings.inc:863` |
| `set_custom_entries` | Lock screen | NOT_TESTED | `sloppy_settings.inc:864` |
| `set_custom_entries` | Now Playing | NOT_TESTED | `sloppy_settings.inc:865` |
| `set_custom_entries` | Cover Flow | NOT_TESTED | `sloppy_settings.inc:866` |
| `set_custom_entries` | Screensaver | NOT_TESTED | `sloppy_settings.inc:867` |
| `set_custom_entries` | Language | NOT_TESTED | `sloppy_settings.inc:868` |
| `set_custom_entries` | Text size | NOT_TESTED | `sloppy_settings.inc:869` |
| `set_custom_entries` | Keyboards | NOT_TESTED | `sloppy_settings.inc:870` |
| `set_custom_entries` | Lyrics | NOT_TESTED | `sloppy_settings.inc:871` |
| `set_library_entries` | All songs | NOT_TESTED | `sloppy_settings.inc:889` |
| `set_library_entries` | Albums | NOT_TESTED | `sloppy_settings.inc:890` |
| `set_library_entries` | Artists | NOT_TESTED | `sloppy_settings.inc:891` |
| `set_library_entries` | Album artists | NOT_TESTED | `sloppy_settings.inc:892` |
| `set_library_entries` | Files | NOT_TESTED | `sloppy_settings.inc:893` |
| `set_library_entries` | Library options | NOT_TESTED | `sloppy_settings.inc:894` |
| `set_library_entries` | Lyrics and covers | NOT_TESTED | `sloppy_settings.inc:895` |
| `set_library_entries` | Update database | NOT_TESTED | `sloppy_settings.inc:896` |

## Page constructors (including dynamic titles)

One row per `page_new(...)` call site in Sloppy. Nonliteral expressions are shown verbatim and must be expanded against actual runtime conditions; multiple call sites may open the same visible page.

| Page title expression | Status | Source |
|---|---|---|
| `const char *title` | NOT_TESTED | `sloppy.c:2460` |
| `""` | NOT_TESTED | `sloppy.c:4946` |
| `"Albums"` | NOT_TESTED | `sloppy.c:5621` |
| `"Songs"` | NOT_TESTED | `sloppy.c:5788` |
| `name` | NOT_TESTED | `sloppy.c:6154` |
| `"Album artists"` | NOT_TESTED | `sloppy.c:6210` |
| `TG_NAME(id)` | NOT_TESTED | `sloppy.c:6250` |
| `"Artists"` | NOT_TESTED | `sloppy.c:6338` |
| `name` | NOT_TESTED | `sloppy.c:6416` |
| `"Genres"` | NOT_TESTED | `sloppy.c:6447` |
| `"Years"` | NOT_TESTED | `sloppy.c:6488` |
| `"Reset all settings?"` | NOT_TESTED | `sloppy.c:7175` |
| `"Music"` | NOT_TESTED | `sloppy.c:7433` |
| `"Dual boot screen"` | NOT_TESTED | `sloppy.c:7533` |
| `"Open Rockbox?"` | NOT_TESTED | `sloppy.c:7542` |
| `"2048"` | NOT_TESTED | `sloppy_2048.inc:456` |
| `v->title` | NOT_TESTED | `sloppy_abs.inc:238` |
| `have ? s.name : "Audiobookshelf"` | NOT_TESTED | `sloppy_abs.inc:1213` |
| `"Settings icon"` | NOT_TESTED | `sloppy_appearance.inc:909` |
| `"Theme"` | NOT_TESTED | `sloppy_appearance.inc:997` |
| `"Home layout"` | NOT_TESTED | `sloppy_appearance.inc:1069` |
| `"Now Playing"` | NOT_TESTED | `sloppy_appearance.inc:1253` |
| `"USB mode screen"` | NOT_TESTED | `sloppy_appearance.inc:1322` |
| `"Cover Flow"` | NOT_TESTED | `sloppy_appearance.inc:1336` |
| `"Lock screen"` | NOT_TESTED | `sloppy_appearance.inc:1355` |
| `"Screen sleep"` | NOT_TESTED | `sloppy_appearance.inc:1408` |
| `"Sound effects"` | NOT_TESTED | `sloppy_appearance.inc:1419` |
| `for_wall ? "Wallpaper color" : "Accent color"` | NOT_TESTED | `sloppy_appearance.inc:1599` |
| `lock ? "Lock wallpaper" : "Home wallpaper"` | NOT_TESTED | `sloppy_appearance.inc:1752` |
| `"Arcade"` | NOT_TESTED | `sloppy_arcade.inc:382` |
| `r->name` | NOT_TESTED | `sloppy_arcade.inc:1279` |
| `title` | NOT_TESTED | `sloppy_arcade.inc:1414` |
| `name` | NOT_TESTED | `sloppy_arcade.inc:1432` |
| `"Pairing"` | NOT_TESTED | `sloppy_bluetooth.inc:999` |
| `mac ? "Rename" : "Player name"` | NOT_TESTED | `sloppy_bluetooth.inc:1177` |
| `"SBC quality"` | NOT_TESTED | `sloppy_bluetooth.inc:1221` |
| `d->name` | NOT_TESTED | `sloppy_bluetooth.inc:1250` |
| `"Forget device?"` | NOT_TESTED | `sloppy_bluetooth.inc:1317` |
| `"Bluetooth"` | NOT_TESTED | `sloppy_bluetooth.inc:1538` |
| `"Receive from phone"` | NOT_TESTED | `sloppy_bluetooth.inc:1896` |
| `""` | NOT_TESTED | `sloppy_books.inc:643` |
| `view == BK_V_FINISHED ? "Finished" : "Continue listening"` | NOT_TESTED | `sloppy_books.inc:849` |
| `key` | NOT_TESTED | `sloppy_books.inc:877` |
| `which == AB_S_SERIES ? "Series" : "Authors"` | NOT_TESTED | `sloppy_books.inc:913` |
| `"Library"` | NOT_TESTED | `sloppy_books.inc:1072` |
| `"Audiobooks"` | NOT_TESTED | `sloppy_books.inc:1141` |
| `pls_name` | NOT_TESTED | `sloppy_browse.inc:239` |
| `"Rename"` | NOT_TESTED | `sloppy_browse.inc:320` |
| `t` | NOT_TESTED | `sloppy_browse.inc:351` |
| `t` | NOT_TESTED | `sloppy_browse.inc:525` |
| `"Playlists"` | NOT_TESTED | `sloppy_browse.inc:622` |
| `"Playroom"` | NOT_TESTED | `sloppy_browse.inc:682` |
| `"Car mode"` | NOT_TESTED | `sloppy_car.inc:329` |
| `"Flip a Coin"` | NOT_TESTED | `sloppy_chance.inc:940` |
| `"Magic 8 Ball"` | NOT_TESTED | `sloppy_chance.inc:1578` |
| `"Chess"` | NOT_TESTED | `sloppy_chess.inc:1720` |
| `"Clicker"` | NOT_TESTED | `sloppy_clicker.inc:377` |
| `"Erase GabagoolOS data?"` | NOT_TESTED | `sloppy_erase.inc:120` |
| `name` | NOT_TESTED | `sloppy_files.inc:580` |
| `k < 0 ? "New folder" : "Rename"` | NOT_TESTED | `sloppy_files.inc:696` |
| `"Already there"` | NOT_TESTED | `sloppy_files.inc:841` |
| `title` | NOT_TESTED | `sloppy_files.inc:1106` |
| `t` | NOT_TESTED | `sloppy_files.inc:1448` |
| `fm_base(path)` | NOT_TESTED | `sloppy_files.inc:1707` |
| `fm_base(path)` | NOT_TESTED | `sloppy_files.inc:1868` |
| `title` | NOT_TESTED | `sloppy_files.inc:2085` |
| `"Flappy Bird"` | NOT_TESTED | `sloppy_flappy.inc:893` |
| `"Here lies..."` | NOT_TESTED | `sloppy_grave.inc:231` |
| `"Skip Graveyard"` | NOT_TESTED | `sloppy_grave.inc:380` |
| `title` | NOT_TESTED | `sloppy_history.inc:365` |
| `title` | NOT_TESTED | `sloppy_history.inc:601` |
| `"For you"` | NOT_TESTED | `sloppy_history.inc:837` |
| `"Lyrics and covers"` | NOT_TESTED | `sloppy_libjob.inc:202` |
| `"Pin to start"` | NOT_TESTED | `sloppy_metro.inc:1573` |
| `"Metronome"` | NOT_TESTED | `sloppy_metronome.inc:195` |
| `b` | NOT_TESTED | `sloppy_mixtape.inc:375` |
| `"Choose Food"` | NOT_TESTED | `sloppy_pet.inc:588` |
| `pet.crisis ? "Needs Help" : "Manic"` | NOT_TESTED | `sloppy_pet.inc:646` |
| `"End Pet Life?"` | NOT_TESTED | `sloppy_pet.inc:726` |
| `"Pocket Pet"` | NOT_TESTED | `sloppy_pet.inc:772` |
| `"Choose a Pet"` | NOT_TESTED | `sloppy_pet.inc:941` |
| `"Name Your Pet"` | NOT_TESTED | `sloppy_pet.inc:998` |
| `"Games"` | NOT_TESTED | `sloppy_pet.inc:1134` |
| `titles[kind]` | NOT_TESTED | `sloppy_pet_games.inc:1036` |
| `"Song info"` | NOT_TESTED | `sloppy_playback.inc:125` |
| `"Save preset"` | NOT_TESTED | `sloppy_playback.inc:2341` |
| `t` | NOT_TESTED | `sloppy_playback.inc:2843` |
| `"Find headphones"` | NOT_TESTED | `sloppy_playback.inc:2886` |
| `"Headphones"` | NOT_TESTED | `sloppy_playback.inc:2903` |
| `t` | NOT_TESTED | `sloppy_playback.inc:3116` |
| `"Equalizer"` | NOT_TESTED | `sloppy_playback.inc:3145` |
| `"Tone tuning"` | NOT_TESTED | `sloppy_playback.inc:3508` |
| `"Playback"` | NOT_TESTED | `sloppy_playback.inc:3552` |
| `"Sleep timer"` | NOT_TESTED | `sloppy_playback.inc:4148` |
| `"Display & lock"` | NOT_TESTED | `sloppy_playback.inc:4178` |
| `"Podcasts"` | NOT_TESTED | `sloppy_podcast.inc:398` |
| `"Unfollow"` | NOT_TESTED | `sloppy_podcast.inc:833` |
| `""` | NOT_TESTED | `sloppy_podcast.inc:869` |
| `"Find a podcast"` | NOT_TESTED | `sloppy_podcast.inc:993` |
| `pod_find_q` | NOT_TESTED | `sloppy_podcast.inc:1025` |
| `""` | NOT_TESTED | `sloppy_podcast.inc:1110` |
| `"Add by address"` | NOT_TESTED | `sloppy_podcast.inc:1178` |
| `"Import or export"` | NOT_TESTED | `sloppy_podcast.inc:1207` |
| `"Downloads"` | NOT_TESTED | `sloppy_podcast.inc:1368` |
| `"24 Points"` | NOT_TESTED | `sloppy_points.inc:319` |
| `"Music Bip Bop Smarty"` | NOT_TESTED | `sloppy_quiz.inc:2279` |
| `"Music Bip Bop Smarty"` | NOT_TESTED | `sloppy_quiz.inc:2555` |
| `"Sloppy FM"` | NOT_TESTED | `sloppy_radio.inc:1594` |
| `"Ragdoll"` | NOT_TESTED | `sloppy_ragdoll.inc:1004` |
| `"Contents"` | NOT_TESTED | `sloppy_reader.inc:789` |
| `name` | NOT_TESTED | `sloppy_reader.inc:844` |
| `"Books"` | NOT_TESTED | `sloppy_reader.inc:1183` |
| `"Phone remote"` | NOT_TESTED | `sloppy_remote.inc:371` |
| `"Screensaver"` | NOT_TESTED | `sloppy_saver.inc:352` |
| `"User token"` | NOT_TESTED | `sloppy_scrobble.inc:196` |
| `"Last.fm"` | NOT_TESTED | `sloppy_scrobble.inc:283` |
| `"Last.fm password"` | NOT_TESTED | `sloppy_scrobble.inc:336` |
| `"Scrobbling"` | NOT_TESTED | `sloppy_scrobble.inc:392` |
| `artists ? "Artists" : "Albums"` | NOT_TESTED | `sloppy_search.inc:120` |
| `scope == SQ_SCOPE_SETTINGS ? "Search settings" : "Search"` | NOT_TESTED | `sloppy_search.inc:716` |
| `"Advanced"` | NOT_TESTED | `sloppy_settings.inc:1254` |
| `"Settings"` | NOT_TESTED | `sloppy_settings.inc:1275` |
| `"Customization"` | NOT_TESTED | `sloppy_settings.inc:1300` |
| `"Library options"` | NOT_TESTED | `sloppy_settings.inc:1341` |
| `"Folders to scan"` | NOT_TESTED | `sloppy_settings.inc:1427` |
| `"Split on"` | NOT_TESTED | `sloppy_settings.inc:1494` |
| `"Keep together"` | NOT_TESTED | `sloppy_settings.inc:1517` |
| `"Your library"` | NOT_TESTED | `sloppy_settings.inc:1576` |
| `"Settings layout"` | NOT_TESTED | `sloppy_settings.inc:1638` |
| `"Impulse responses"` | NOT_TESTED | `sloppy_settings.inc:1797` |
| `"Sound"` | NOT_TESTED | `sloppy_settings.inc:2091` |
| `"Buttons"` | NOT_TESTED | `sloppy_settings.inc:2240` |
| `"Notification Center"` | NOT_TESTED | `sloppy_settings.inc:2530` |
| `"Arrange Music"` | NOT_TESTED | `sloppy_settings.inc:2610` |
| `"Arrange apps and games"` | NOT_TESTED | `sloppy_settings.inc:2667` |
| `"Time and power"` | NOT_TESTED | `sloppy_settings.inc:2733` |
| `"Lyrics"` | NOT_TESTED | `sloppy_settings.inc:2834` |
| `"Language"` | NOT_TESTED | `sloppy_settings.inc:2911` |
| `slot ? "Second keyboard" : "First keyboard"` | NOT_TESTED | `sloppy_settings.inc:2948` |
| `"Keyboards"` | NOT_TESTED | `sloppy_settings.inc:2969` |
| `"Text size"` | NOT_TESTED | `sloppy_settings.inc:3001` |
| `"Screenshot"` | NOT_TESTED | `sloppy_shot.inc:313` |
| `"Snake"` | NOT_TESTED | `sloppy_snake.inc:1651` |
| `"Spacey Lines"` | NOT_TESTED | `sloppy_spacey.inc:446` |
| `"Freaky Spoon"` | NOT_TESTED | `sloppy_spoon.inc:1583` |
| `spo.name[0] ? spo.name : "Spotify playlist"` | NOT_TESTED | `sloppy_spotify.inc:206` |
| `"Spotify playlists"` | NOT_TESTED | `sloppy_spotify.inc:276` |
| `"Find a station"` | NOT_TESTED | `sloppy_stations.inc:500` |
| `"Internet radio"` | NOT_TESTED | `sloppy_stations.inc:536` |
| `hero ? "" : v->title` | NOT_TESTED | `sloppy_subsonic.inc:193` |
| `"Search"` | NOT_TESTED | `sloppy_subsonic.inc:981` |
| `"Music servers"` | NOT_TESTED | `sloppy_subsonic.inc:1257` |
| `id ? s.name : "Add a server"` | NOT_TESTED | `sloppy_subsonic.inc:1329` |
| `"Sudoku"` | NOT_TESTED | `sloppy_sudoku.inc:501` |
| `"Start over?"` | NOT_TESTED | `sloppy_taste.inc:719` |
| `"Your taste"` | NOT_TESTED | `sloppy_taste.inc:2303` |
| `"Hidden artists"` | NOT_TESTED | `sloppy_taste.inc:2460` |
| `"Previous version"` | NOT_TESTED | `sloppy_update.inc:269` |
| `"Software update"` | NOT_TESTED | `sloppy_update.inc:396` |
| `"Wi-Fi"` | NOT_TESTED | `sloppy_wifi.inc:763` |
| `ssid` | NOT_TESTED | `sloppy_wifi.inc:824` |
| `"Other network"` | NOT_TESTED | `sloppy_wifi.inc:902` |
| `"Transfer music"` | NOT_TESTED | `sloppy_wifi.inc:958` |
| `"Time zone"` | NOT_TESTED | `sloppy_wifi.inc:1054` |

Inventory checksum: **39** Settings/Customization/Library static entries and **164** `page_new` call sites, counted from this source snapshot. Not yet a complete runtime inventory: row actions, conditional submenus, generated search/file/library rows and dialogs need traversal. Do not change `NOT_TESTED` to `VERIFIED` without a corresponding physical observation and regression check.
