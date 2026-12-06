# M6 performance measurements

All CPU figures are **per core** and normalized using target `/proc/stat` (two cores, ~99.3 ticks/core/s measured). Baseline is the currently installed binary, not the latest source branch. Raw samples: host-local `~/.hermes/cache/scratch/m6-baseline-20261206.json`; no credentials copied into this repository.

| Mode / date | Player / device evidence | CPU | Memory / other | Status |
|---|---|---|---|---|
| 2026-12-06, dark screen, playback stopped after attempted shutdown | boot ID `bd67f010-4a1d-4811-a45d-2e9340135a83`, PID 27823; `bl_power=4`, PCM `SETUP`; installed player SHA-256 `cb0bb3c94d30909f83fa16fe89f19452382c8738c6b68915a9a5e96aa878e231` | main thread +1212 ticks / 12.15s = **99.8%** of one core; other 3 threads 0.0% | VmRSS 19,480 kB, VmHWM 21,548 kB, 4 threads, 9 fd, MemAvailable 579,076→579,176 kB | `FAILED` — not a normal idle baseline: player stuck after power-off request |

The previous player log ended `power: off, the card let go`; launcher stderr ended `M6_DISPLAY_CLOSED frames=1394 retired=1394 failed=0`; the player remained running in a distinct PID namespace with `CapEff=0`. Source `system-fiio-m6.c:power_off()` calls `system("poweroff")` then `while(1)`. This supports, but does not by itself prove, the failure mechanism. Neither USB power draw nor a healthy idle/playback CPU baseline is yet measured.

Guarded candidate PID 14967 (same boot, on-screen software first frame) was sampled over 13.02 seconds: main thread +143 ticks (11.0% of one core), second thread +43 ticks (3.3%), other two 0; fd 16→16, MemAvailable 564,644→564,816 kB, backlight `0`, PCM `SETUP` at the sample boundary. A one-time `/proc/14967/status` read showed VmRSS 11,132 kB, VmHWM 11,144 kB and four threads. These are **brief screen-on observations**, not healthy idle/playback baselines or a matched optimization comparison. The unattended watchdog restored the old pair after 120 seconds. The current host sample script misparses RSS/HWM fields as `None`; use the direct status read until corrected. Raw sample: host-local `~/.hermes/cache/scratch/m6-baseline-20261206.json` (last invocation).

## Measurements still required

- UI input-to-present/frame p50, p95, p99, max, stalls >50/100/500 ms, by screen, before and after each UI fix. The existing `lag:` log has examples of 105–106 ms drawing and a 1002 ms stall from a prior run; it is **not** a percentile baseline.
- Healthy screen-on/off idle and playback CPU, context-switch rates, IRQ/wakeup counters, current/voltage, battery run-down and temperature under matched conditions.
- PSS from `/proc/<pid>/smaps` (no `smaps_rollup` in this kernel), RSS, VmHWM, fd, threads before/after repeated action cycles; XRUN counts and audible output on every audio optimization.

Do not compare a failed-shutdown spin with a normal idle run and call the difference an idle optimization. Do not claim 24-hour playback or p99 UI latency from a single snapshot.
