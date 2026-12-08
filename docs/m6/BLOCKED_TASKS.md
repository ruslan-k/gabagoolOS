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

## P0-0 the device is not measurable: leaked adb watchdogs — RESOLVED 2026-12-07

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

Cleared 2026-12-07 without a reboot, over ADB as root.

The respawner was not the script but a live process: PID 2126 carrying
`/system/bin/sh /data/adb/service.d/adb_watchdog.sh`, alive since boot. Renaming
the file does not touch it. Killing 2126 and then the 332 children it owned
(`cut -d' ' -f1 /data/local/tmp/wdpid.txt | xargs kill -9`) took the device from

    load 278, procs_running 39, 1246 threads, /proc/stat idle frozen
  to
    load 5.8, procs_running 1, 181 threads

in about three minutes, measured at idle. `adb_watchdog.sh` was then restored in
`/data/adb/service.d/` (copy kept at `adb_watchdog.sh.bak-respawn`) so ADB over
network survives a reboot, and `init.svc.adbd` is running with 5555 listening.

Two things this established, which the earlier note got wrong:

- The spawner refills from its own PID, not from the file, so a file-only fix
  (rename or edit) does nothing to an already-running loop. Check the PPID of
  the flock before and after any kill; if it stays constant, the parent is alive.
- `ps | grep adb_watchdog` returning 0 is not evidence of absence — it is the
  same truncation trap as the guard bug. The per-PID `cmdline` scan is the only
  valid count, and it also counts *your own* shell when the pattern is part of
  your command line, so a "wd=N" that will not go below a small number is
  usually self-matching.

The measurability blocker is closed. P0-2, P0-3, P0-5 and the whole of P2-1 are
now unblocked as far as the device is concerned; what remains is that they need
Linux mode, which needs a physical button press.

## Device access status

The M6 selects Linux with a marker file, not a button menu: arm
`/cache/compasos/boot-once` (or the persistent default) and power-cycle the
device; the p28 selector reads it. A one-shot boot returns to Android after
180 s. Work that needs an interactive Linux session cannot start unattended
without arming that marker first, and the production gate still refuses an
uncommitted player (see TEST_RESULTS, 2026-12-08). Work that needs only host
builds and simulator runs is unaffected, and that is where the backlog below
continues.

## P1-12 art_scaled_test.c — the harness eats a build log from another machine

`apps/sloppy/tests/run-art-scaled-test.sh` does not compile anything itself: it
reads `$repo/../build-support/compile-sloppy.log`, finds a compile line, and
reuses that line's flags. On this host `build-support/` has never existed, so the
test dies on `FileNotFoundError: .../build-support/compile-sloppy.log`.

The log cannot be regenerated here the way it was made: `make -n` and `make V=1`
in the containerised sim tree print no compiler line for `apps/sloppy/sloppy.o`
(the tree is quiet), so there is no source of that line.

Fixed while looking: the line matcher was hard-coded to `'gcc-15 -I'`, a Fedora
compiler name, so the test could not run on any other machine even with a log.
It is now `re.search(r'gcc(-\d+)? .*-I', l)`.

To clear it: either teach the script to build the target with the include list it
already carries (it appends a complete `-I` set itself; only the `-D` flags come
from the log), or make the sim's make emit its command line so the log can be
generated on any host. The first is the smaller change and does not need a log at
all.

## Analog output: what is measured, what is needed

Status: BLOCKED_EXTERNAL until one of the two missing instruments exists.

Measured on the device, in this order, so the next person does not repeat it:

- The PCM ring holds the source signal and ALSA never underruns in 100 s of
  playback (`audio: N underruns` never appears; `hw_ptr` advances).
- The route is on and stays on: `AudioMixer CH1 Mixer En` On,
  `AudioMixer Mixer En` On, `CH1 DOUT Select` AIF4IN, `CH1 XFS` 64fs, read once
  a second for eight seconds with nothing reverting.
- The clocks run and do not change: `d1_dispaud_mi2s` 90 316 796 Hz, enabled,
  prepare 2/2; `d1_dispaud_mixer` 22 579 199 Hz.
- The codec registers do not move while the sound disappears (`0x07` stays
  0x80, `0x0f/0x10` stay 0x0f, `0x11` stays 0xff over 24 s).
- Android's own `tinyplay` on the same file is equally silent after the first
  second, so the fault is not in this player's PCM code.

Open mismatch worth the next hour: `hw_params` is 44100 Hz while
`AudioMixer CH1 Master PCM Sample Rate` is 8KHz and accepts only 8, 16, 24 and
32KHz. Whether the music path crosses that mixer or bypasses it through AIF4IN
decides whether the stream rate must change or the route must be switched. The
one attempt at 32KHz could not be trusted because the playback start itself
failed.

What would settle it, cheapest first:

1. The kernel's `sound/soc/samsung/samsung-i2s.c` for this firmware, to read what
   `Unable to configure i2s gpio as default` means and when the driver gates the
   bit clock. Not present in any tree on this host.
2. A logic analyser or scope on the I2S lines during the first two seconds and
   after, to see whether the data line keeps toggling.
3. A person with headphones to say whether sound continues past the first
   seconds at a level the microphone cannot resolve.
