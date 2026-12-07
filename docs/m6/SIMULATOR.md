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
