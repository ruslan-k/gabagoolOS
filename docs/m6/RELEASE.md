# Cutting a pre-release

```sh
export PATH=<buildroot>/output/host/bin:$PATH
make -C m6-arm-active -j8
utils/m6-native/make-release.sh --player ../m6-arm-active/rockbox.m6 \
    --version v1.2.9-m6-alpha.1
```

The script refuses a dirty tree (the identity would be wrong) and refuses a
name that is not a pre-release. It writes `dist/<version>/` with the player,
`SHA256SUMS` and a manifest carrying the artifact hash, the repository commit
at packaging time, the upstream base and target, and the pre-release status.

Nothing here proves the artifact runs: a Stable name needs the hardware,
installation and recovery gates from `docs/m6/` first, and the analog audio
output is still unverified.
