# Contributing

## Before you write code

Read `docs/m6/FUNCTIONAL_MATRIX.md`, `BLOCKED_TASKS.md` and `TEST_RESULTS.md`.
Statuses there are evidence-based; do not mark something verified because it
compiles.

## Build and test

```sh
bash tests/run-all-host-tests.sh          # host regression, no device
make -C m6-arm-active -j8                 # ARM player (buildroot toolchain)
# simulator (headless, container):
podman run --rm -v "$PWD/..":/w:z -w /w/gabagoolos/sim-build \
    localhost/m6-gabagool-ubuntu:22.04 make -j8
```

A skipped test is a skip, not a pass. Never delete a regression test to get a
green run.

## Device work

- Only synthetic cards under `/data/local/tmp` for tests; the user's music is
  not test data.
- Run device tests through the launcher, not by starting the player by hand.
- Stop exactly the process you started, and leave the device in a clean state
  (no leftover mounts, no session lock).
- Any change to audio hardware, power, suspend, boot, deployment or the
  installer needs an independent review before it is used on hardware.

## Commits

- One logical change per commit; describe what was measured, not only what
  changed.
- Changes taken from upstream GabagoolOS carry `Upstream: 6b6db49 <subject>`.
- No force push. Keep the M6 checkpoint tags intact.
