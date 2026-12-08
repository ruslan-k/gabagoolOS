#!/bin/sh
# A saved volume above the configured limit must not reach the DAC at boot.
# Runs the simulator with a synthetic config.cfg; skips without a simulator.
set -eu
cd "$(dirname "$0")/.."
SIM=${SIM:-sim-build/rockboxui}
[ -x "$SIM" ] || { echo "saved-volume-test: no simulator, skip"; exit 77; }

ROOT=$(mktemp -d "${TMPDIR:-/tmp}/m6-savedvol.XXXXXX")
mkdir -p "$ROOT/.gabagoolos-m6" "$ROOT/.rockbox/sloppy"
TOK=0123456789abcdef0123456789abcdef
printf '%s\n' "$TOK" > "$ROOT/.rockbox/sloppy/remote-phones"
cat > "$ROOT/.gabagoolos-m6/config.cfg" <<'EOF'
volume: 0
volume limit: -37
EOF

SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
    "$SIM" --root "$ROOT" >"$ROOT/sim.out" 2>&1 &
pid=$!
trap 'kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null || true; rm -rf "$ROOT"' EXIT

i=0
while [ $i -lt 60 ]; do
    curl -s -m 1 -o /dev/null http://127.0.0.1:4400/api/hello && break
    i=$((i + 1)); sleep 0.25
done
curl -s -m 1 -o /dev/null http://127.0.0.1:4400/api/hello \
    || { echo "saved-volume-test: simulator did not start" >&2; exit 1; }

vol=$(curl -s -m 2 -H "Cookie: gbtok=$TOK" http://127.0.0.1:4400/api/now \
      | sed 's/.*"vol":\([0-9]*\).*/\1/')
# -37 dB is 50 % of the -74..0 range; an unclamped 0 dB would read 100
[ "$vol" = 50 ] || { echo "saved-volume-test: vol=$vol, want 50" >&2; exit 1; }
echo "saved-volume-test: ok (saved 0 dB clamped to the -37 dB limit)"
