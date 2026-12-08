# Building

Three builds exist. None of them needs a personal path; each takes the
toolchain from the environment.

## Host regression tests (no device, seconds)

```sh
bash tests/run-all-host-tests.sh
```

The two art tests compile with the current simulator's flags; when no
`sim-build/` is present they exit 77 with a reason, and the suite reports that
as a skipped suite. With the simulator built they run, and both pass on the M6
configuration.

CI does that build itself: the workflow configures and makes the simulator in
a sibling directory on Ubuntu 22.04, then runs the same suite. A skipped suite
exits 77 and fails the job, so a green run means every suite actually ran.

## Simulator (headless)

`sim-build/` builds with the host compiler; the container image is only a
pinned Ubuntu 22.04 to keep the result reproducible:

```sh
podman run --rm -v "$PWD/..":/w:z -w /w/gabagoolos/sim-build \
    localhost/m6-gabagool-ubuntu:22.04 make -j8
```

Run it headless - `SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy` - and point
`--root` at a scratch directory. Details in [SIMULATOR.md](SIMULATOR.md).

## Player for the M6 (cross)

Buildroot musl toolchain, static, ARMv8-A in AArch32:

```sh
export PATH=<buildroot>/output/host/bin:$PATH
make -C m6-arm-active -j8          # produces m6-arm-active/rockbox.m6
```

The result is a single dynamic musl binary. `strings` on it must show no
`rockbox.r1`, no `PLAN %s`, no `.rockbox/update/`: those strings mean the R1
updater got linked in, and `tests/run-ota-guard-test.sh` fails on purpose.

CI builds the same player from a clean checkout with Bootlin's
`armv7-eabihf--musl--stable-2024.02-1` (GCC 12.3) and the same commands, so a
toolchain is not needed on the development host. `pcm-m6.c` defines
`SYS_clock_gettime` as 263 when a musl header hides the time32 name; the M6
kernel's clock ABI is still that syscall.

## What the build needs from the firmware

The player uses the kernel and the driver nodes of the installed Linux
environment, not its own hardware drivers. Codec, mixer and PCM come from
ALSA; the display comes from the DECON framebuffer; the card is mounted by
the launcher. There are no vendor blobs in this repository.
