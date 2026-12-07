# The simulator

The port had no simulator because three things were missing, not one:

1. `firmware/target/hosted/sdl/sim-ui-defines.h` had no block for a 480x800
   panel, so any sim build stopped at `#error no UI defines`.
2. `uisimulator/bitmaps/UI-fiiom6linux.bmp` did not exist - the device frame
   every target ships. Ours is a plain 530x900 border; the LCD is drawn into it
   at (25, 50).
3. The app calls two symbols that a sim build does not contain:
   `m6_headphones_inserted()` (the M6 hardware layer) and `sl_net_wifi_up()`
   (the WLAN stack). `uisimulator/common/stubs.c` now answers both under
   `#ifdef SIMULATOR`.

## Build

Ubuntu 22.04 is the environment: a Fedora-built `tools/*` binary needs
GLIBC_2.38 and will not run where the build expects GLIBC_2.35. The image
`localhost/m6-gabagool-ubuntu:22.04` already has SDL2, gcc and make.

```sh
podman run --rm --userns=keep-id -v ~/m6-build:/w:z \
  -w /w/gabagoolos/sim-build localhost/m6-gabagool-ubuntu:22.04 \
  sh -c 'make -j8'
```

Remove any host-built `tools/` binaries first (`bmp2rb`, `convbdf`, ...) so the
container rebuilds them for itself; they are not tracked by git.

Output: `sim-build/rockboxui` (24 MB). It links against nothing the host lacks -
`ldd rockboxui | grep "not found"` is empty on Bazzite - so it runs there too.

## Run

```sh
cd ~/m6-build/gabagoolos/sim-build
./rockboxui --root ~/m6-build/gabagoolos/simdisk
```

`--root` sets the player's home; without it the player looks for
`/.gabagoolos-m6` and logs `read_bmp_file: can't open ... tango_icons` once per
icon.

Headless (no display): `SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy ./rockboxui`
starts every thread and the tagcache, and reports `could not set sample rate to
0 hz` - the dummy audio device. That is enough to prove the process runs, not
enough to prove it plays.

On a display the window appears under the title from `UI_TITLE`, so
`xdotool search --name FiiO` finds it.

## Driving it: the phone remote

The player serves its own remote API, and in a simulator it is just as available
as on the device - which makes it the UI harness: no button map, no window
focus, no synthetic input.

It listens on `127.0.0.1:4400`. `/api/hello` answers without a token; everything
else wants `Cookie: gbtok=<32 hex>`. Pairing normally shows a code on the panel,
but the tokens live in a plain file the player reads once per process, so a test
puts one there before starting:

```sh
printf '0123456789abcdef0123456789abcdef\n' > <root>/.rockbox/sloppy/remote-phones
```

Then `/api/search?q=<text>` lists songs with ids, `/api/play?t=<id>` plays one,
`/api/now` reports `playing`, `pos`, `len` and the tags, `/api/cmd?c=` takes
pause/next/prev, `/api/seek`, `/api/vol`, `/api/queue`.

`tests/sim-playback-check.sh <id>...` plays each id and watches the position.

## What that has proved

Seven synthetic 3 s files (440 Hz, one each of WAV, FLAC, MP3, AAC/M4A, Ogg
Vorbis, Opus, ALAC/M4A), played in turn:

```
id=0 wav    pos=2740ms len=3000ms PLAYED      id=4 ogg    pos=2660ms len=3000ms PLAYED
id=1 flac   pos=2739ms len=3000ms PLAYED      id=5 opus   pos=2993ms len=3006ms PLAYED
id=2 mp3    pos=2743ms len=3030ms PLAYED      id=6 alac   pos=2693ms len=3000ms PLAYED
id=3 aac    pos=2739ms len=3023ms PLAYED
```

HOST_VERIFIED, in the simulator. Not the device: the same files on the M6 still
have no way to start, because the sandbox never loads a track.

The limit of the measurement: the player resets `pos` to 0 when a track ends and
a 0.5 s poll cannot see the last sample, so the check asks for 80% of the length
rather than the end. A codec that decoded two thirds of a file and then failed
would pass it.

## Headless

The window is optional and, on a machine someone is using, unwanted:

```sh
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy ./rockboxui --root <root>
```

Playback is unaffected - a 3 s FLAC through the remote API reports
`playing:true` and `pos` 743 -> 1439 -> 2182 -> 2879 ms - and nothing appears on
screen. With a real window on this host, two players can end up alive at once
(each `pkill` missed the other), the second cannot bind 4400, and the API then
describes the wrong process: `playing:false, pos:0` while the other one plays.
Kill and verify zero before starting; that mistake cost an hour.

## A monitored run

`tests/sim-soak.sh [minutes] [out.csv]` does what a soak is for: it starts the
player headless and detached, queues the card, and every 5 s records the
position and length the player reports beside RSS, threads and CPU from
`/proc/<pid>`. It stops early on a stall (position frozen while playing), a dead
process, or RSS above 200 MB; it re-fills the queue when it runs out; it always
kills the player on exit.

A 15-minute run, 7 synthetic 3 s files:

```
verdict=PASS reason=OK elapsed=900s playing=750s rss_peak=26332kB
181 samples, threads 5 throughout
```

750 of 900 s is the honest number: the other 150 s are the gaps between queue
rounds, where the sample lands after a track ended and before the next one
starts. It is not a measurement of audio continuity - `playing` is what the
player says about itself.

Two things cost an hour each and are worth knowing before writing another
harness against this API: a play issued before the audio path is up is dropped
with no error (wait ~12 s after `/api/hello`), and a single `/api/play` plays one
track and stops - the queue (`&m=queue`, then play the first) is what advances.

## What the simulator cannot do yet: navigate

`/api/cmd?c=shot` saves a real screenshot - `Screenshots/gabagoolOS <date>.png`,
480x800, and the home screen in it renders completely (status bar with the clock
and battery, the Music banner, six tiles, the APPS & GAMES header).

Navigation does not work. The port's own command file
(`<rockbox dir>/sloppy/cmd`, `m6_cmd_poll`) is read on the device and is ignored
in the simulator: the file is never truncated. The player is alive - it writes
`battery.csv` and `sloppy.log` in the same directory - but its log stops at
"database: no changes" about 20 s in and nothing periodic happens after that, so
the loop that would call `m6_cmd_poll` is parked.

Tried and did not help: making the SDL message loop wait with a 100 ms timeout
and post a wakeup each time (`button_queue_post(SDLK_UNKNOWN, 0)`). The build was
fine and the command file still went unread, so the wait is not the SDL queue.
Reverted rather than kept as dead code.

So: the API drives playback, screenshots show any screen the player happens to
be on, and moving between screens needs a button map for this target or the
device itself.

## The command file still does not work here

After moving `m6_cmd_poll()` into the LVGL loop (where it does work on the
device: `tap 240 100` opens the Music page and the file is emptied), the
simulator still leaves `cmd` untouched. Replacing the clock-based rate limit
with a call counter did not change it either, and the guess that started this -
that `sl_ms()` stands still in the simulator - is therefore unproven.

Two `rockboxui` processes were alive at the same time during that test, which is
its own trap, but a single instance was not tried afterwards. Whoever picks this
up: `pgrep -x rockboxui` must be empty, then one instance, then `cmd`.
### Why, as far as this went

`LOG_DIR` is `/.gabagoolos-m6/sloppy/` - an absolute path that the simulator's
file layer redirects under `--root`. A probe inside `m6_cmd_poll` printed the
path and the result of `open`: the path is right and **the open succeeds**. The
file is still never emptied, so what fails is the positional read or the
truncate that follows, not the lookup. The device, with real syscalls, empties
the same file at the same code.

That makes it a gap in the simulator's file emulation, not a player bug. Next
place to look: `FS_PREFIX(pread)` / `FS_PREFIX(ftruncate)` in the SDL target's
file layer.
