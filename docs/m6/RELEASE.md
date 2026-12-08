# Cutting a stable release

```sh
export PATH=<buildroot>/output/host/bin:$PATH
make -C m6-arm-active -j8
M6_STABLE_GATE=verified \
utils/m6-native/make-release.sh --player ../m6-arm-active/rockbox.m6 \
    --version v1.2.9-m6
```

The script refuses a dirty tree, every `-alpha`/`-beta`/`-rc` name, and a
stable name unless `M6_STABLE_GATE=verified` is set by the caller. It writes
`dist/<version>/` with the player, `SHA256SUMS` and a manifest carrying the
artifact hash, the repository commit at packaging time, the upstream base and
target, and the release status.

Nothing here proves the artifact runs: `M6_STABLE_GATE=verified` is only the
caller's assertion that the hardware, installation, update/rollback and
regression gates in `docs/m6/` passed. Do not set it for an untested build.
