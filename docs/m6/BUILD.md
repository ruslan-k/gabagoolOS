# Building

Three builds exist. None of them needs a personal path; each takes the
toolchain from the environment.

## Host regression tests (no device, seconds)

```sh
bash tests/run-all-host-tests.sh
```

Two art tests skip themselves when the saved `compile-sloppy.log` is missing
(`exit 77`): a skip is not a pass, and the suite reports it as one skipped
suite on purpose.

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

The result is a single static binary. `strings` on it must show no
`rockbox.r1`, no `PLAN %s`, no `.rockbox/update/`: those strings mean the R1
updater got linked in, and `tests/run-ota-guard-test.sh` fails on purpose.

## What the build needs from the firmware

The player uses the kernel and the driver nodes of the installed Linux
environment, not its own hardware drivers. Codec, mixer and PCM come from
ALSA; the display comes from the DECON framebuffer; the card is mounted by
the launcher. There are no vendor blobs in this repository.
