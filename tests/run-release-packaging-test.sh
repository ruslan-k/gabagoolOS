#!/bin/sh
# make-release.sh's identity: manifest, checksum and tarball agree; a dirty
# tree, a pre-release name and a stable name without the gate assertion are
# refused. Runs in a throwaway git repository so the real checkout can be dirty.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/m6-release.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/utils/m6-native"
cp "$repo/utils/m6-native/make-release.sh" "$work/utils/m6-native/"
cp "$repo/utils/m6-native/make-candidate.sh" "$work/utils/m6-native/"
printf 'fake player\n' > "$work/player"
printf 'dist*\n' > "$work/.gitignore"
(
    cd "$work"
    git init -q
    git config user.email test@example.invalid
    git config user.name test
    git add .
    git commit -qm init
    M6_STABLE_GATE=verified utils/m6-native/make-release.sh --player player --version v1.2.9-m6 --out dist >/dev/null
)
stage="$work/dist/v1.2.9-m6"
[ -f "$stage/rockbox.m6" ] && [ -f "$stage/MANIFEST.txt" ] && [ -f "$stage/SHA256SUMS" ] || { echo "FAIL: release files missing"; exit 1; }
sha=$(sha256sum "$stage/rockbox.m6" | cut -d' ' -f1)
grep -qx "sha256: $sha" "$stage/MANIFEST.txt" || { echo "FAIL: manifest sha does not match"; exit 1; }
grep -qx "repo_commit_at_packaging: $(git -C "$work" rev-parse HEAD)" "$stage/MANIFEST.txt" || { echo "FAIL: manifest commit does not match"; exit 1; }
grep -q "upstream_target: v1.5 6b6db49326069b4c8f53fd8b6005b12a90f0dc4c" "$stage/MANIFEST.txt" || { echo "FAIL: upstream identity missing"; exit 1; }
(cd "$stage" && sha256sum -c SHA256SUMS >/dev/null) || { echo "FAIL: SHA256SUMS does not verify"; exit 1; }
tar -tzf "$work/dist/v1.2.9-m6.tar.gz" | grep -qx "v1.2.9-m6/rockbox.m6" || { echo "FAIL: tarball lacks the player"; exit 1; }

if (cd "$work" && M6_STABLE_GATE=verified utils/m6-native/make-release.sh --player player --version v1.2.9-m6 --out dist2 >/dev/null 2>&1); then
    : # a clean tree is allowed to package again
else
    echo "FAIL: a clean tree could not package"; exit 1
fi
printf 'dirty\n' >> "$work/player"
if (cd "$work" && M6_STABLE_GATE=verified utils/m6-native/make-release.sh --player player --version v1.2.9-m6 --out dist3 >/dev/null 2>&1); then
    echo "FAIL: a dirty tree was packaged"; exit 1
fi
if (cd "$work" && utils/m6-native/make-release.sh --player player --version v1.2.9-m6 --out dist4 >/dev/null 2>&1); then
    echo "FAIL: a stable name was accepted without the gate"; exit 1
fi
if (cd "$work" && M6_STABLE_GATE=verified utils/m6-native/make-release.sh --player player --version v1.2.9-m6-alpha.9 --out dist5 >/dev/null 2>&1); then
    echo "FAIL: a pre-release name was accepted"; exit 1
fi
# The candidate path must package with the same identity checks but never
# claim stability, and must refuse a stable name so it cannot be used to
# sidestep the gate.
printf 'clean\n' > "$work/player"
(cd "$work" && git add . && git commit -qm clean)
if (cd "$work" && utils/m6-native/make-candidate.sh --player player --version v1.2.9-m6 --out dist6 >/dev/null 2>&1); then
    echo "FAIL: the candidate script accepted a stable name"; exit 1
fi
(cd "$work" && utils/m6-native/make-candidate.sh --player player --version v1.2.9-m6-candidate --out dist7 >/dev/null)
grep -qx "release_status: candidate" "$work/dist7/v1.2.9-m6-candidate/MANIFEST.txt" || {
    echo "FAIL: candidate manifest does not say candidate"; exit 1; }
grep -qx "stable_gate: unverified" "$work/dist7/v1.2.9-m6-candidate/MANIFEST.txt" || {
    echo "FAIL: candidate manifest claims a gate"; exit 1; }
grep -qx "  clean_install: blocked" "$work/dist7/v1.2.9-m6-candidate/MANIFEST.txt" || {
    echo "FAIL: candidate manifest hides that install is untested"; exit 1; }
grep -qx "repo_commit_at_packaging: $(git -C "$work" rev-parse HEAD)" "$work/dist7/v1.2.9-m6-candidate/MANIFEST.txt" || {
    echo "FAIL: candidate manifest commit does not match"; exit 1; }
if (cd "$work" && utils/m6-native/make-candidate.sh --player player --version v1.2.9-m6-candidate --out dist8 >/dev/null 2>&1); then
    :
fi
printf 'dirty\n' >> "$work/player"
if (cd "$work" && utils/m6-native/make-candidate.sh --player player --version v1.2.9-m6-candidate --out dist9 >/dev/null 2>&1); then
    echo "FAIL: the candidate script packaged a dirty tree"; exit 1
fi
echo "PASS: release manifest, checksum, tarball, dirty-tree, gate, pre-release and candidate checks"
