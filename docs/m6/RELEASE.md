# Cutting a stable release

## Current state: no stable release is cuttable

A stable `vX.Y.Z-m6` needs the install, update, uninstall and rollback legs to
have passed on hardware. **There is no installer for a stock M6 yet**
(`docs/m6/INSTALL.md`), so those legs cannot be run and `M6_STABLE_GATE` must
not be set. Anything packaged without them is a candidate, not a release.

For testers, `make-candidate.sh` packages with the same identity checks and a
manifest that records `release_status: candidate`, `stable_gate: unverified` and
each install leg as `blocked`:

```sh
utils/m6-native/make-candidate.sh --player ../m6-arm-active/rockbox.m6 \
    --version v1.6-m6-candidate
```

It refuses a stable name, so it cannot be used to sidestep the gate. The host
test covers both directions: stable names rejected, and the manifest actually
saying candidate/blocked rather than leaving it to the reader to assume.

## When an installer exists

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
