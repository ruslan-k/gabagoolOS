#!/bin/sh
# make-release.sh --player FILE --version vX.Y.Z-m6-alpha.N [--out DIR]
#
# Packages one player binary with the identity a user needs to check what they
# downloaded: the exact commit, the upstream base, and a checksum.  It refuses
# to build a "stable" name: that gate needs hardware verification this script
# cannot see.
set -eu
PLAYER=""; VERSION=""; OUT=dist
while [ $# -gt 0 ]; do
    case $1 in
        --player) PLAYER=${2:-}; shift 2 ;;
        --version) VERSION=${2:-}; shift 2 ;;
        --out) OUT=${2:-}; shift 2 ;;
        *) echo "usage: $0 --player FILE --version vX.Y.Z-m6-alpha.N [--out DIR]" >&2; exit 2 ;;
    esac
done
[ -n "$PLAYER" ] && [ -f "$PLAYER" ] || { echo "FAIL: --player must be an existing file" >&2; exit 2; }
case $VERSION in
    v*-m6-alpha.*|v*-m6-beta.*|v*-m6-rc.*) ;;
    *) echo "FAIL: version '$VERSION' is not a pre-release name (vX.Y.Z-m6-alpha.N)" >&2; exit 2 ;;
esac

root=$(git -C "$(dirname "$0")/../.." rev-parse --show-toplevel)
commit=$(git -C "$root" rev-parse HEAD)
dirty=$(git -C "$root" status --porcelain | wc -l)
[ "$dirty" = 0 ] || { echo "FAIL: working tree is dirty; release identity would be wrong" >&2; exit 1; }

stage=$OUT/$VERSION
rm -rf "$stage"; mkdir -p "$stage"
cp "$PLAYER" "$stage/rockbox.m6"
sha=$(sha256sum "$stage/rockbox.m6" | cut -d' ' -f1)

cat > "$stage/MANIFEST.txt" <<EOF
version: $VERSION
artifact: rockbox.m6
sha256: $sha
repo_commit_at_packaging: $commit
upstream_base: v1.2.9 4521bd0b7e9439dbd2cda40cd0f6051315f2f47c
upstream_target: v1.5 6b6db49326069b4c8f53fd8b6005b12a90f0dc4c (partially integrated)
device: FiiO M6 only
status: pre-release; analog audio output is not verified
EOF
(cd "$stage" && sha256sum rockbox.m6 > SHA256SUMS)
tar -C "$OUT" -czf "$OUT/$VERSION.tar.gz" "$VERSION"
echo "$VERSION $sha $OUT/$VERSION.tar.gz"
