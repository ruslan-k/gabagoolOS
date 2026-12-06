# Blocked tasks and why

Each entry names the blocker and exactly what would clear it. A blocked task
never blocks the rest of the backlog.

## P0-1 safe test mode — blocked by design, not by the device

Requirement: run a candidate build on the real M6 without a production deploy,
without weakening the production gate, without writing to the user's card.

Attempted: an App session started from `m6-player-gate.sh` under a hold file,
with the App tree on `/data/m6-app`, hashes in `committed.sha256`, and a fresh
settings case per session. Ten host tests were written against the real scripts.

Why it stopped: the gate change was sound, but the session script buried the
child's PID inside a function (`p=$!` after an `exec ... &` wrapper), so `wait`
reported success for a player still running. Two rounds of that mistake, then a
third one in the test harness, means the design is too clever for a shell
script: it needs a process wrapper that reports the player's status (a small C
helper like the existing `m6-gaba-launch`, which already waits and forwards the
exit code), not another shell function.

Clears when: either
1. the session uses `m6-gaba-launch`'s own supervision (it already forks,
   waits and forwards signals) and the gate only needs to start it under a
   hold — then one host test per behaviour is enough; or
2. a hosted smoke test under Android proves the port runs at all, which
   removes the need for a native test mode before the first device run.

Prototype for reference: `~/.hermes/cache/scratch/m6-app-wip/` (not committed).

## P0-2 24-hour playback soak — blocked by P0-1

Needs a way to start playback on the device and keep it there. No soak result
may be reported until a monitored 24-hour run exists.

## P0-3 deploy transaction on the device — blocked by P0-1

The deploy, guard and boot-gate changes are committed and host-tested, but not
installed. Installing them means the production path, which is exactly what
P0-1 exists to avoid until it has been proven.

## Device access status

The M6 requires a physical button press to leave Android / select the Linux
boot. Work that needs Linux-mode SSH (SSH on `127.0.0.1:32222`) cannot start
unattended. Work that needs only host builds and simulator runs is unaffected,
and that is where the backlog below continues.
