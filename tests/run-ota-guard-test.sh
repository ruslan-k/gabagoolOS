#!/bin/sh
# The M6 build must never carry the R1 updater: sloppy_ota.c hard-codes
# .rockbox/rockbox.r1 and would install an R1 package over this player.
# Two independent checks: the source routing in apps/SOURCES, and the
# strings actually present in the ARM artifact.
set -e
cd "$(dirname "$0")/.."
ART=${M6_ARTIFACT:-../m6-arm-active/rockbox.m6}

fail() { echo "ota-guard-test: FAIL: $*" >&2; exit 1; }

# 1. Source routing.
sources=apps/SOURCES
[ -f "$sources" ] || fail "no $sources"
block=$(sed -n '/defined(FIIO_M6_LINUX) && !defined(SIMULATOR)/,+1p' "$sources")
case "$block" in
    *sloppy/sloppy_ota_m6.c*) ;;
    *) fail "FIIO_M6_LINUX does not select sloppy_ota_m6.c" ;;
esac
case "$block" in
    *sloppy/sloppy_ota.c*) fail "FIIO_M6_LINUX also selects the R1 updater" ;;
    *) ;;
esac

# 2. Artifact strings.
if [ ! -f "$ART" ]; then
    echo "ota-guard-test: SKIP (no artifact at $ART)"
    exit 0
fi
for marker in 'rockbox.r1' 'PLAN %s' '.rockbox/update/'; do
    if strings "$ART" | grep -qF "$marker"; then
        fail "M6 artifact contains the R1 updater marker '$marker'"
    fi
done

echo "ota-guard-test: ok (M6 sources select the stub, artifact is clean)"
