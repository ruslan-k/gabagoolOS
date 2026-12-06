# M6 guarded triple deployment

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
- `shadow` — `M6_DEPLOY_SHADOW=<dir>` (must resolve inside `/data`; the target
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

## Post-deploy verification (device)

- three target hashes equal the candidate list,
- `/run/m6-power-request` absent, accept recorded with the commit id,
- supervisor log contains `M6_PRESENT frames=1` and PCM advances without XRUN,
- SSH answers on a fresh connection.

The physical screen and audible output stay `UNVERIFIED` until a real display
observation exists. Hardware power-off and reboot stay `NOT_TESTED`.
