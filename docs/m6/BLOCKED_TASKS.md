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

Progress (`aaeda46`): the launcher takes `--player=REL` and runs a candidate
inside the same sandbox — same credentials, namespaces, capability drop,
readonly mounts. Argument parsing has one test (`run-launcher-args-test.sh`:
unknown flags, empty path, a path climbing out, `--self-test` with extras all
exit 2; a valid candidate path gets past parsing). Process supervision was not
rewritten: `m6_gaba_launch` already does it and `launcher_lifecycle_test` already
proves it (80/81 propagate, SIGTERM to a stuck child yields 137 with ESRCH).

All four review requirements are now in the launcher:

- isolation (`00d87df`): a non-default `--player` binds
  `/data/m6-candidate-data` over `/usr/data`, so settings, caches and any
  library database stay out of the user's configuration;
- exclusion (`00d87df`): `mkdir("/data/m6-candidate-run")` is the lock — `flock`
  is unusable here (Android's sh gets EBADF), and `mkdir` with EEXIST would let
  the loser through. The parent removes it after `wait_child`, so a child killed
  by a signal cannot leave it behind;
- record (`bbc5e66`): one line per session in `/data/m6-candidate-session.log`,
  `<sha256> player=<path> exit=<rc> verdict=CANDIDATE_PASS|CANDIDATE_FAIL`.
  SHA-256 is computed in the launcher; checked against `sha256sum` on 0/1/55/56/
  64-byte and 100 KB inputs;
- read-only card (`7e1ce7f`): a candidate's card mount is remounted
  `MS_RDONLY`.

What is left before the first physical run is no longer code: a candidate build
has to be placed under the device root, and the device has to be reachable
(load 275 at last contact, needs a reboot the operator has to perform).
Nothing here writes a production marker, so a session cannot look like an
ACCEPTED state.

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

## P0-0 the device is not measurable: leaked adb watchdogs — BLOCKED_EXTERNAL

Found 2026-12-07, before any test run. The M6 sat at load average 210-248 on a
4-core part with 7.5 h uptime, and `/proc/stat` showed ~100 % in *system* time
with idle unchanged. Every test number taken in that state is meaningless.

Cause: `/data/adb/service.d/adb_watchdog.sh` guards itself with

    ! /system/bin/ps | /system/bin/grep -q "[a]db_watchdog.sh"

but that file's own command line is `/system/bin/sh
/data/adb/service.d/adb_watchdog.sh`, so the pattern matches the guard itself.
The test was always true and a new watchdog started every 60 s: 415 orphaned
`/system/bin/sh` processes, all reparented to a dead PID, all idle in `poll`.

Consequence for the harness: `m6-gaba-gate.sh` walked `/proc/*/fd` with a
`readlink` per descriptor. A `fork` costs ~0.25 s here (SELinux source-type
checks), so with ~570 processes and 10k+ descriptors the gate cannot finish —
measured: still running after 180 s, and `ps`-based sampling no longer completes
either. That scan now runs one `ls -l <pid>/fd` per process (`925436c`), and the
gate also refuses to start when load is above 8, so a device in this state is
rejected instead of measured. It is still untested on the device, because the
device in this state cannot run anything to completion.

Fixed in the repo: `utils/m6-hosted/adb_watchdog.service.sh` matches the
watchdog's own tmp path and counts, and `tests/run-adb-watchdog-guard-test.sh`
proves the new pattern answers 0/1/0 correctly and that the old one matched the
guard itself.

Fixed in the repo as well: `utils/m6-hosted/m6-gaba-gate.sh` (
`925436c`) is now version-controlled and host-tested
(`tests/run-m6-gate-test.sh`), where before it existed only on the device.

Proof, not inference: `ps` shows these as `/system/bin/sh` (its NAME column is
truncated), so counting them in `ps` output finds none. Reading
`/proc/<pid>/cmdline` per process gives **437** processes whose command line is
`/system/bin/sh /data/local/tmp/adb_watchdog.sh`. A `ps | grep adb_watchdog`
shows 0 — that is the trap that hid this, and the same shape as the guard's own
bug.

Clears when: the device is rebooted and the fixed keep-alive is installed in
`/data/adb/service.d/`, then load average is verified single-digit at idle.
Both are writes to the Magisk hook plus a reboot, so they need the operator.

Also worth checking while there: whether anything else on this host polls via
`com.android.commands.content` — the log showed a steady stream of those VM
starts, which is not normal for an idle player.

## Device access status

The M6 requires a physical button press to leave Android / select the Linux
boot. Work that needs Linux-mode SSH (SSH on `127.0.0.1:32222`) cannot start
unattended. Work that needs only host builds and simulator runs is unaffected,
and that is where the backlog below continues.
