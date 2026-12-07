# Using GabagoolOS on a FiiO M6

This is the player as it behaves today, not as it will behave when the open
items in `KNOWN_ISSUES.md` are closed. If something here disagrees with the
device, the device is right and this file needs a fix.

## What you need

- A FiiO M6 with the Linux environment already installed (see `INSTALL.md`;
  there is no one-click installer yet).
- A microSD card with music on it. The card is mounted read-only into the
  player, so nothing the player does can change your files.
- Headphones. **Analog output is not yet confirmed working** - the digital path
  to the DAC is proven, no tone has been heard. Do not plan on listening until
  `KNOWN_ISSUES.md` says otherwise.

## First start

1. Insert the card, then start the player from the device menu.
2. The first screen is the home screen: a large cover area, the current track,
   and the transport row.
3. Open the library from the home screen. The first scan indexes the card; on a
   full card it takes minutes and the player stays usable while it runs.

## Moving around

- Tap to open, tap an item to play it, and use the back control in the top-left
  corner to go back.
- Swipe to scroll lists; a scrollbar shows position.
- Press and hold a list row or an album cover to open its sheet - the sheet is
  where "Play next" and "Add to queue" live.
- The physical buttons play, pause, skip and change volume.

## Playing music

- Playback controls: play/pause, previous, next, and the position slider.
- Queue: sheets and action rows add to the queue; the queue screen reorders and
  removes entries.
- Shuffle is `Shuffle on` / `Shuffle off`; repeat is `Repeat off`, `Repeat one`,
  `Repeat all`. They apply to the queue you are playing.
- Playlists live in the player's own directory, not on the card.
- Album art is decoded once and cached; a card with large art will fill the
  cache faster, not slower the player.
- Supported formats: MP3, FLAC, WAV, AAC, Ogg Vorbis, Opus, ALAC.

## Settings that matter

- **Brightness** is under Settings -> Appearance, on a slider. The screen going
  dark does not stop playback.
- **Auto power off** is under Settings -> Battery: "When the music stops, Auto
  power off turns the player off N minutes later". It waits while anything is
  playing, so it cannot cut music short.
- **Allow deleting files** in Settings is off by default; with it off the card
  cannot be changed from the player.
- Appearance also holds the theme, accent colour, cover size and icon size.

Where settings live: the player keeps them in its own directory on the data
partition (`/.gabagoolos-m6`), not on the card, so swapping cards does not lose
them.

## The card

- With "Allow deleting files" off, nothing writes to the card. Playlists and
  settings are on the data partition, so swapping cards does not lose them.
- A failed or unreadable track is reported in the log and the queue moves on;
  the player does not stop because one file is bad.

## Updating

See `UPDATE.md`. The short version: download the artifact, check its SHA-256,
and use `utils/m6-native/m6-update.sh` with the right `--root`; it keeps a
verified backup of the previous binary and reads the new one back. It does not
run the player for you - a replacement is not a passing verdict.

## When something goes wrong

- **Player will not start, launcher says `expected Gabagool binary`**: the file
  is not owned by uid 0 or is group/world writable. Fix with
  `chown 0:0` and `chmod 755`; the update tool does this for you.
- **No sound**: expected today; see `KNOWN_ISSUES.md`. Do not chase settings.
- **A track fails**: the player moves to the next one and logs the failure; it
  does not stop the queue.
- **The screen is black but music plays**: the display blanked. Tap or press a
  button; if it stays black, `RECOVERY.md`.

## What this player is not

It is not an official FiiO firmware, it is not affiliated with FiiO, and it is
not a stable release: it is a development build published as a pre-release so
that the work can be tested by other people. Back up anything you care about
before installing.
