# Cutting a Release

## Current state: candidate bundles only (`stable_gate: unverified`)

A stable `vX.Y.Z-m6` tag requires hardware verification of the frozen candidate bundle **plus** hardware-verified clean installation, update, uninstall, and rollback legs on a compatible FiiO M6.

- The self-contained hosted bundle builder (`utils/m6-hosted/build-hosted-bundle.sh`) and transactional rooted-stock installer (`utils/m6-hosted/m6-hosted-install.sh`) are implemented and verified across host fake-ADB + fault-injection tests (`tests/run-hosted-install-test.sh`).
- However, clean-stock hardware install/recovery has not yet been executed on a clean rooted stock M6 (never wipe the sole working M6 without explicit owner permission), and unrooted stock onboarding remains `BLOCKED_EXTERNAL` (`docs/m6/INSTALL.md`).
- Therefore, **do not set `M6_STABLE_GATE=verified`** yet, and **never replace assets under an existing published release tag** — every new verified build gets a new immutable version tag.

## Freezing an immutable hosted candidate bundle

```sh
sh utils/m6-hosted/build-hosted-bundle.sh \
    --version v1.5.1-m6-candidate \
    --player m6-arm-build/rockbox.m6 \
    --codecs-dir m6-arm-build/lib/rbcodec/codecs \
    --cc /path/to/toolchain/bin/arm-buildroot-linux-musleabihf-gcc \
    --build-dir m6-arm-build \
    --out dist/hosted
```

This refuses a dirty git tree, refuses stale binaries older than source files, refuses any BTstack binary by filename or ELF symbols, compiles `m6-gaba-launch`, `m6-wpa-ctrl-scan`, and `m6-seccomp-wrap` directly from `HEAD`, stages musl runtime libs and all 42 codecs, and emits build-time `PROVENANCE.json`, `MANIFEST.txt`, and `SHA256SUMS`.

## Packaging a single-binary archive bound to build provenance

Keep single-binary outputs in a separate directory (`dist/binary`) from hosted bundles (`dist/hosted`):

```sh
# Candidate archive (never claims stability)
sh utils/m6-native/make-candidate.sh \
    --player m6-arm-build/rockbox.m6 \
    --provenance dist/hosted/v1.5.1-m6-candidate/PROVENANCE.json \
    --version v1.5.1-m6-candidate \
    --out dist/binary

# Stable release archive (ONLY after all hardware, clean-install, update, and recovery gates pass)
M6_STABLE_GATE=verified sh utils/m6-native/make-release.sh \
    --player m6-arm-build/rockbox.m6 \
    --provenance dist/hosted/v1.5.1-m6/PROVENANCE.json \
    --version v1.5.1-m6 \
    --out dist/binary
```

`make-release.sh` refuses a dirty tree, every `-alpha`/`-beta`/`-rc` name, a missing `M6_STABLE_GATE=verified`, a missing `--provenance PROVENANCE.json`, or any mismatch between `PROVENANCE.json` (`source_commit`, `rootfs/opt/gabagool/rockbox.m6`) and `HEAD`/`--player`. Never forge `M6_STABLE_GATE=verified`, `ACCEPTED`, or `RESTORED`.
