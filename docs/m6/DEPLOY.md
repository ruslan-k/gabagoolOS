# M6 guarded triple deployment

**NO-GO for production at `0488295`.** This document contains historical designs and is not an executable installation recipe. The production state/backup/journal currently defaults to `/run/m6-session/prod`, but `/run` is tmpfs; an interrupted transaction can be invisible after reboot. The installed gate is an older unsafe version, and the deployed old supervisor does not honor the STOP marker. Moreover, `install_new` acquires an exclusive DEPLOY lock **before** setting STOP, whereas gate holds a shared DEPLOY lock for the player lifetime. Fix these blockers and verify device recovery before using `start`, `daemon`, `accept` or `restore` in production. Shadow drills only; see [PROGRESS.md](PROGRESS.md).

Three files move together and are restored together. Nothing here touches
kernel, DTB, p28, recovery, partitions, media or the power backend.

## Files

- player:     `/data/local/br/opt/gabagool/rockbox.m6`
- launcher:   `/usr/sbin/m6-gaba-launch`
- supervisor: `/etc/m6-gabagool.sh`

All three are installed `root:root` with mode `0755`; restored copies get the
same mode, so the watchdog restores exactly what it backed up.

## Who does what

The host never writes a target. It stages, uploads and drops request files; the
device-side `deploy.sh` owns every state change. Requests are **files**, never
signals, so a stale PID can never be acted on.

```
idle --start--> INSTALLING --> ARMED --accept--> ACCEPTED
                     |            |
                     +--timeout / mismatch / restore--> RESTORING --> RESTORED
```

`$here` (`/run/m6-deploy-<stamp>` on the device):

```
old/<name>  old.sha256      installed originals + their digests
new/<name>  new.sha256      candidates + their digests
state                       idle|INSTALLING|ARMED|ACTIVE|ACCEPTED|RESTORING|RESTORED|FAILED
watchdog.log                every transition, append-only
accept.req  restore.req     host requests (presence / contents only)
```

## Sequence

1. Host copies the installed originals to `old/` and the candidates to `new/`,
   writes both manifests (`<sha256>  <basename>`, exactly three lines each),
   uploads the directory with `umask 077` and re-reads every hash on the device.
2. `deploy.sh check` — manifests valid and the targets hold *one* consistent
   set (`installed=original|candidate`). A mixed tree fails with
   `DEPLOY_CHECK_MIXED` and never prints `check_ok`.
3. `deploy.sh start [budget]` — one foreground session: validate, write
   `/run/m6-deploy-stop`, wait for the launcher to leave (the supervisor stops
   its own child), stage `*.deploy-new` beside each target, verify each staged
   file, `mv -f` all three, re-verify, then supervise for `budget` seconds
   (default 120). Exit status 0 = accept/restore, 1 = rolled back.
4. The stop marker exists for the whole session: the supervisor logs
   `GABA_NATIVE_DEPLOY_STOPPED` and holds instead of relaunching, so BusyBox
   respawn cannot start a mixed triple.
5. `deploy.sh accept <commit>` — only from `ACTIVE`, only once. The session
   re-verifies all three candidate hashes before clearing the stop marker and
   writing `ACCEPTED`; a mismatch rolls back instead.
6. Anything else — budget expiry, drift while `ACTIVE`, an explicit `restore`
   — goes to `RESTORING`, restores all three, re-verifies, clears the stop
   marker and `/run/m6-power-request`, and writes `RESTORED`.

## `deploy.sh` subcommands

- `check` — manifests + live consistency, read-only.
- `start [budget]` / `daemon [budget]` — run the transaction (foreground /
  background). The shell session that launches it must stay alive.
- `accept <commit>` — request acceptance; the running session performs it.
- `restore` — explicit rollback; from `idle`/`RESTORED`/`FAILED` it runs at
  once, otherwise the session picks up `restore.req`.
- `status` — state, stop marker, accept request, active root.

## Safety properties

- **Hash-only identity.** Files are recognised and verified by SHA-256. No PID
  or start time is stored and the script delivers no signal: the launcher is
  only observed (`/proc/*/cmdline`, `kill -0` liveness probe) until the
  supervisor has stopped it.
- **No partial swap.** Every file is written as `*.deploy-new` in its own
  directory, verified, then renamed; a failure drops the staged copies and
  restores.
- **No self-retriggering rollback.** `start` requires the originals in place,
  so an armed session never rolls back an untouched tree; `ACTIVE` is entered
  only after all three candidate hashes match.
- **Errors keep state honest.** `restore_originals` returns instead of `exit`;
  a failure sets `FAILED` rather than leaving `RESTORING` forever.
- **Monotonic clock.** Deadlines use `/proc/uptime`, so a missing RTC or a clock
  jump cannot expire or extend the budget.
- **Test isolation.** `M6_DEPLOY_TEST=1` requires `M6_DEPLOY_ROOT`; without it
  every command refuses. Tests run the real script against a fake root.

## Regression tests

`python3 -m unittest discover -s utils/m6-native/tests -p 'test_*.py'` —
deploy sandbox tests plus the shutdown suite: clean/mixed check, missing
sandbox root, corrupt backup, install + timeout rollback, accept kept, accept
refused outside `ACTIVE`, explicit idempotent restore, power-latch preservation,
leftover staging removal, supervisor sharing the stop marker, refusal when the
stop marker cannot be created, refusal of a second concurrent session,
rollback-only mode rejecting acceptance, reversible deployment hold, and "no PID
is ever signalled".

## Interlocks that are never cleared implicitly

- `/run/m6-deploy-stop` — the deployment hold. The supervisor **exits** when it
  disappears, so BusyBox init relaunches the restored files. Permanent holds
  (power latch, smoke hold) still use `m6_hold()` and never return.
- `/run/m6-power-request` — the shutdown latch set by a player exit code 80/81.
  A restore keeps it unless `M6_DEPLOY_CLEAR_POWER=1` is passed explicitly.
- `$here/lock` (`M6_DEPLOY_LOCK` overrides) — exclusive transaction ownership.
  A second `start` is refused as `DEPLOY_BUSY`.

## Isolation modes

Three modes decide which tree a command may touch; nothing else can change it.

- `prod` — neither variable set. Targets under `/`, markers in `/run`.
- `shadow` — `M6_DEPLOY_SHADOW=<dir>` (must resolve inside `/data` or the
  mounted microSD `/run/m6-sd`; the target
  tree, both markers, the lock and the state all live inside it). Nothing
  outside the shadow directory is ever named, so a drill cannot reach the
  player. `M6_DEPLOY_SHADOW_ALLOW=<same dir>` exists only so tests can exercise
  the identical path checks in a temporary directory; any other value is
  rejected.
- `test` — `M6_DEPLOY_TEST=1` plus `M6_DEPLOY_ROOT`; used by the sandbox suite.

Rollback-only mode (`start <budget> rollback-only` or
`M6_DEPLOY_ROLLBACK_ONLY=1`) rejects acceptance, never clears the power latch,
and refuses to run in `prod` at all — a drill must be a shadow drill.
`M6_DEPLOY_DEBUG_STDERR=1` keeps the session log on stderr instead of
`watchdog.log` and exists for tests only.

## Interrupted transactions

Every swap is journalled (`journal`: name + digest per renamed file) before the
rename, so a transaction that dies mid-install leaves evidence on disk instead
of a silent mixed triple.

- `deploy.sh recover` — safe to run any number of times. `idle`/`RESTORED` is a
  no-op; any other state restores the three originals and re-verifies them.
  `start` runs it automatically before arming.
- Staging is retried once before it reports `DEPLOY_STAGE_FAILED`, so a short
  storage stall does not turn into a failed deployment.
- `RESTORING` is only written after the stop marker exists and reads back;
  `FAILED` is the honest terminal state when restoration itself fails.

Still missing for a reboot-safe design (review P0-4, open): the session lives in
`/run` tmpfs, so after a power loss the originals and the journal are gone.
Moving the session to `/data/m6-deploy-session` and calling `recover` from a
player gate that is not part of the triple (`/etc/m6-player-gate.sh`, inittab
entry) is the agreed next step and is not implemented yet.

## Player gate (execution exclusion)

`utils/m6-native/m6-player-gate.sh` replaces the inittab entry
(`::respawn:/bin/sh /etc/m6-player-gate.sh`) and is deliberately **not** part of
the triple.

1. `flock -s -n 8` on `/run/m6-deploy.lock`; if a transaction is live the gate
   drops fd 8 and `exec sleep 5` (init respawn is rate-limited, so a burst of
   respawns cannot hammer the locks).
2. `flock -x 9` on `/run/m6-player-exec.lock`, held for the whole player
   lifetime.
3. Refuses to start while any directory under `/run/m6-session/` is not
   `idle|RESTORED|ACCEPTED`; an unreadable state counts as unfinished. On the
   held path both lock fds are dropped **before** `exec sleep 30`, otherwise the
   operator's `recover` could never take them.

Production sessions always live in `/run/m6-session/prod` (`M6_DEPLOY_STATE_DIR`
overrides); the deployer refuses to start if that directory cannot be created.
Shadow drills keep their session inside the shadow tree.

The gate does **not** recover. An earlier version did, which the review rejected
(discovered vanished `/run` sessions, shadow invocation path, deadlock against
its own recovery, `|| true` ignored failures). Recovery is operator-driven:
`deploy.sh recover`, and the boot path fails closed instead.

The deployer takes the same two files: shared DEPLOY while preparing, and
**exclusive DEPLOY + exclusive EXEC for every mutation**. A running or starting
player therefore aborts a restore/install before anything is touched
(`DEPLOY_ABORT NO_EXCLUSIVE_ACCESS`); inside a transaction ownership is
continuous (`own_exec=1`), so rollback never re-opens a lock it already holds.

Device evidence (2026-12-06, temporary copy in `/run`, original gate untouched):
an `INSTALLING` session → gate alive, EXEC free (recoverable); `ARMED` → still
held; `RESTORED` → supervisor starts, DEPLOY and EXEC both busy for a deployer;
after the player exits both locks are free again.

## States and what removes a hold

`idle → INSTALLING → ARMED → ACTIVE → ACCEPTED` are forward; `RESTORING →
RESTORED` is the only clean way back; `MIXED` and `FAILED` are honest failure
states that **keep** the hold so nothing can launch a mixture.

- `RESTORED` is written *before* the hold is removed, and only after all three
  originals verify again.
- `ACCEPTED` is written *before* the hold is removed, and only after all three
  candidate hashes verify. It is terminal for `recover`; drift after acceptance
  is reported (`DEPLOY_ACCEPTED_DRIFTED`) instead of being silently rolled back.
- `abandon()` removes the hold only for `idle` (originals proven intact).
- A missing `state` file next to an existing `journal` reads as `unknown`, never
  as `idle`.
- `start` refuses a tree that is not the originals; run `recover` first.

## Interrupted transactions

Every swap is journalled (name + digest) before the rename. `deploy.sh recover`
is safe to run any number of times and is the only way back from `MIXED`.
Session state lives in one directory (`<shadow>/session` or `$here`).

## First device exercise (shadow drill)

Approved by review as the only form of on-device testing until the gate exists:

`M6_DEPLOY_SHADOW=/data/m6-deploy-shadow /data/m6-deploy-shadow/deploy.sh start <budget> rollback-only`

Targets, markers and lock all resolve inside the shadow tree; `rollback-only`
refuses to run in `prod`. Result of the first drill on the device (boot id
`bd67f010-4a1d-4811-a45d-2e9340135a83`):

```
DEPLOY_SESSION_STARTED here=/data/m6-deploy-shadow budget=10
DEPLOY_WATCHDOG_READY rollback_only=1
DEPLOY_INSTALLED
DEPLOY_TIMEOUT
DEPLOY_RESTORED
```

Shadow targets returned to the original digests, `/data/.../deploy-stop` was
cleared, and the three production files kept the digests
`cb0bb3c9…`, `e661581d…`, `06ed6338…` — the transaction engine stages,
verifies, swaps, times out and restores correctly on real hardware and real
storage. The shadow tree is left in place for the next drill.

## Post-deploy verification (device)

- three target hashes equal the candidate list,
- `/run/m6-power-request` absent, accept recorded with the commit id,
- supervisor log contains `M6_PRESENT frames=1` and PCM advances without XRUN,
- SSH answers on a fresh connection.

The physical screen and audible output stay `UNVERIFIED` until a real display
observation exists. Hardware power-off and reboot stay `NOT_TESTED`.
