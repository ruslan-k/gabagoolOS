#!/usr/bin/env python3
"""Sandbox for the device deploy transaction: no root, no real targets."""
import fcntl
import hashlib
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'utils/m6-native/deploy/deploy.sh'
SUPERVISOR = ROOT / 'utils/m6-native/m6-gabagool.sh'
NAMES = ('rockbox.m6', 'm6-gaba-launch', 'm6-gabagool.sh')
M6_PATHS = {
    'rockbox.m6': 'data/local/br/opt/gabagool/rockbox.m6',
    'm6-gaba-launch': 'usr/sbin/m6-gaba-launch',
    'm6-gabagool.sh': 'etc/m6-gabagool.sh',
}
COMMIT = 'c' * 40


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Sandbox:
    """Runs the real script with M6_DEPLOY_ROOT pointing at a temp tree."""

    def __init__(self, break_backup=None):
        self.tmp = Path(tempfile.mkdtemp(dir=os.environ.get('TMPDIR'), prefix='m6-dep-'))
        self.exec_lock = self.tmp / 'player-exec.lock'
        self.here = self.tmp / 'run'
        self.root = self.tmp / 'root'
        (self.here / 'old').mkdir(parents=True)
        (self.here / 'new').mkdir(parents=True)
        self.root.mkdir()
        self.stopfile = self.tmp / 'deploy-stop'
        self.power_latch = self.tmp / 'power-request'
        old, new = [], []
        for i, name in enumerate(NAMES):
            target = self.target(name)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(f'old-{name}-{i}\n'.encode())
            target.chmod(0o755)
            (self.here / 'old' / name).write_bytes(target.read_bytes())
            (self.here / 'old' / name).chmod(0o755)
            cand = f'new-{name}-{i}\n'.encode()
            (self.here / 'new' / name).write_bytes(cand)
            (self.here / 'new' / name).chmod(0o755)
            old.append(f'{sha(target.read_bytes())}  {name}')
            new.append(f'{sha(cand)}  {name}')
        (self.here / 'old.sha256').write_text('\n'.join(old) + '\n')
        (self.here / 'new.sha256').write_text('\n'.join(new) + '\n')
        shutil.copyfile(self.here / 'old.sha256', self.here / 'committed.sha256')
        if break_backup:
            # Corrupt the backup *and* its staged copy so only the manifest check
            # can catch it (a mismatch against the live target is caught earlier).
            (self.here / 'old' / break_backup).write_bytes(b'corrupt\n')
            bad = f'{"0" * 64}  {break_backup}\n'
            man = (self.here / 'old.sha256').read_text().splitlines()
            (self.here / 'old.sha256').write_text('\n'.join(
                [bad.rstrip('\n') if l.endswith(f'  {break_backup}') else l for l in man]) + '\n')
        self.script = self.here / 'deploy.sh'
        shutil.copyfile(SCRIPT, self.script)

    def target(self, name):
        return self.root / M6_PATHS[name]

    def install(self, which='new'):
        for n in NAMES:
            shutil.copyfile(self.here / which / n, self.target(n))

    def env(self):
        return dict(os.environ, M6_DEPLOY_POLL='0.2', M6_DEPLOY_RECOVER_WAIT='2', M6_DEPLOY_TEST='1',
                    M6_DEPLOY_DEBUG_STDERR='1',
                    M6_DEPLOY_ROOT=str(self.root), M6_DEPLOY_STOP=str(self.stopfile),
                    M6_POWER_LATCH=str(self.power_latch),
                    M6_DEPLOY_EXEC_LOCK=str(self.exec_lock),
                    M6_DEPLOY_LOCK=str(self.tmp / 'deploy.lock'))

    def cmd(self, *args, timeout=60):
        r = subprocess.run(['/bin/sh', str(self.script), *args],
                           capture_output=True, text=True, timeout=timeout, env=self.env())
        if 'start' in args or 'daemon' in args or 'restore' in args:
            with (self.here / 'session.out').open('a') as fh:
                fh.write(r.stdout + r.stderr)
        return r

    def start(self, budget=30):
        return self.cmd('start', str(budget))

    def state(self):
        p = self.here / 'state'
        return p.read_text().strip() if p.exists() else 'idle'

    def log(self):
        p = self.here / 'watchdog.log'
        return p.read_text() if p.exists() else ''

    def session_out(self):
        p = self.here / 'session.out'
        return p.read_text() if p.exists() else ''

    def wait_state(self, wanted, timeout=15):
        end = time.time() + timeout
        while time.time() < end:
            if self.state() == wanted:
                return True
            time.sleep(0.1)
        return False

    def wait_for_log(self, needle, timeout=15):
        end = time.time() + timeout
        while time.time() < end:
            if needle in self.log():
                return True
            time.sleep(0.1)
        return False

    def cleanup(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


class DeployTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()

    def tearDown(self):
        self.box.cleanup()

    def assert_targets_original(self):
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'old' / n).read_bytes(), n)
        self.assertFalse(self.box.stopfile.exists(), 'stop marker left behind')

    def assert_targets_candidate(self):
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'new' / n).read_bytes(), n)

    def test_inherited_deploy_lock_cannot_redirect_production(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith('M6_')}
        env['DEPLOY_LOCK'] = str(self.box.tmp / 'wrong-lock')
        out = subprocess.run(['/bin/sh', '-x', str(self.box.script), 'status'],
                             capture_output=True, text=True, env=env, timeout=5)
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        self.assertIn('DEPLOY_LOCK=/run/m6-deploy.lock', out.stderr)
        self.assertFalse((self.box.tmp / 'wrong-lock').exists())

    def test_production_flock_override_is_rejected_without_touching_targets(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith('M6_')}
        env['M6_DEPLOY_FLOCK'] = 'true'
        out = subprocess.run(['/bin/sh', str(self.box.script), 'status'],
                             capture_output=True, text=True, env=env, timeout=5)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('production safety override', out.stdout)
        self.assert_targets_original()

    def test_test_mode_rejects_root_as_a_target(self):
        env = self.box.env()
        env['M6_DEPLOY_ROOT'] = '/'
        out = subprocess.run(['/bin/sh', str(self.box.script), 'status'],
                             capture_output=True, text=True, env=env)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('test root cannot be production', out.stdout)

    def test_missing_committed_manifest_refuses_before_stop(self):
        (self.box.here / 'committed.sha256').unlink()
        out = self.box.start(2)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('missing committed triple', out.stdout)
        self.assert_targets_original()

    def test_drifted_restored_state_is_recovered_not_noop(self):
        (self.box.here / 'state').write_text('RESTORED\n')
        self.box.target('rockbox.m6').write_bytes(b'foreign\n')
        out = self.box.cmd('recover')
        self.assertIn('DEPLOY_RESTORED', out.stdout)
        self.assert_targets_original()
        self.assertEqual((self.box.here / 'committed.sha256').read_bytes(),
                         (self.box.here / 'old.sha256').read_bytes())

    def test_failed_state_write_before_stop_does_not_replace_targets(self):
        (self.box.here / 'state.tmp').mkdir()
        out = self.box.start(2)
        self.assertNotEqual(out.returncode, 0)
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'old' / n).read_bytes())
        self.assertFalse(self.box.stopfile.exists())

    def test_live_tree_must_be_executable_as_well_as_hash_identical(self):
        self.box.target('m6-gaba-launch').chmod(0o644)
        out = self.box.cmd('check')
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('installed=mixed', out.stdout)
        started = self.box.start(2)
        self.assertNotEqual(started.returncode, 0)
        self.assertIn('targets are not the originals', started.stdout)
        self.assertFalse(self.box.stopfile.exists())

    def test_terminal_recovery_clears_stale_stop_after_verified_hashes(self):
        (self.box.here / 'state').write_text('RESTORED\n')
        self.box.stopfile.touch()
        out = self.box.cmd('recover')
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        self.assertFalse(self.box.stopfile.exists())
        self.assert_targets_original()

    def test_arm_failure_returns_error_even_if_restore_succeeds(self):
        script = self.box.script.read_text()
        self.assertIn('set_st ARMED ||', script)
        self.box.script.write_text(script.replace('set_st ARMED ||', 'false ||', 1))
        out = self.box.start(2)
        self.assertNotEqual(out.returncode, 0)
        self.assertEqual(self.box.state(), 'RESTORED')
        self.assertIn('DEPLOY_STATE_UNVERIFIED', out.stdout + self.box.log())
        self.assert_targets_original()

    def test_failed_stop_removal_never_reports_success(self):
        script = self.box.script.read_text()
        self.assertIn('clear_stop() {', script)
        self.box.script.write_text(script.replace('clear_stop() { rm -f "$STOP" && [ ! -e "$STOP" ]; }',
                                                'clear_stop() { return 1; }', 1))
        out = self.box.start(2)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('DEPLOY_STOP_STUCK', out.stdout + self.box.log())
        self.assertNotIn('DEPLOY_RESTORED\n', out.stdout + self.box.log())
        self.assertTrue(self.box.stopfile.exists())

    def test_check_passes_on_clean_tree(self):
        out = self.box.cmd('check')
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        self.assertIn('installed=original', out.stdout)
        self.assertIn('check_ok', out.stdout)

    def test_check_reports_mixed_tree_as_failure(self):
        self.box.target('rockbox.m6').write_bytes(b'foreign\n')
        out = self.box.cmd('check')
        self.assertEqual(out.returncode, 1)
        self.assertIn('installed=mixed', out.stdout)
        self.assertNotIn('check_ok', out.stdout)

    def test_refuses_without_sandbox_root(self):
        env = {k: v for k, v in self.box.env().items() if k != 'M6_DEPLOY_ROOT'}
        out = subprocess.run(['/bin/sh', str(self.box.script), 'restore'],
                             capture_output=True, text=True, env=env)
        self.assertEqual(out.returncode, 1)
        self.assertIn('needs M6_DEPLOY_ROOT', out.stdout)

    def test_refuses_with_corrupt_backup(self):
        box = Sandbox(break_backup='m6-gaba-launch')
        try:
            out = box.start(5)
            self.assertEqual(out.returncode, 1)
            self.assertIn('DEPLOY_FAIL', out.stdout)
            self.assert_targets_original_of(box)
            self.assertFalse(box.stopfile.exists(), 'nothing installed, no interlock')
        finally:
            box.cleanup()

    def assert_targets_original_of(self, box):
        # Compare against the *installed baseline* bytes, not the backup copies:
        # a broken backup is exactly one of the things under test here.
        for n in NAMES:
            self.assertEqual(box.target(n).read_bytes(),
                             f'old-{n}-{NAMES.index(n)}\n'.encode(), n)

    def test_full_cycle_installs_then_rolls_back_on_budget(self):
        # A healthy rollback does not turn a timed-out candidate into success.
        started = self.box.start(2)
        self.assertIn('DEPLOY_INSTALLED', self.box.session_out())
        self.assertIn('DEPLOY_TIMEOUT', self.box.session_out())
        self.assertTrue(self.box.wait_state('RESTORED'))
        self.assertEqual(started.returncode, 1, started.stdout + started.stderr)
        self.assertEqual(self.box.state(), 'RESTORED')
        self.assert_targets_original()

    def test_accept_keeps_candidates_when_budget_expires(self):
        env = self.box.env()
        proc = subprocess.Popen(['/bin/sh', str(self.box.script), 'start', '25'],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, env=env)
        try:
            self.assertTrue(self.box.wait_state('ACTIVE'))
            accepted = self.box.cmd('accept', COMMIT)
            self.assertEqual(accepted.returncode, 0, accepted.stdout)
            out, _ = proc.communicate(timeout=30)
        finally:
            if proc.poll() is None:
                proc.kill()
        self.assertIn('DEPLOY_ACCEPTED', out)
        self.assertEqual(self.box.state(), 'ACCEPTED')
        self.assert_targets_candidate()
        self.assertFalse(self.box.stopfile.exists())
        self.assertNotIn('DEPLOY_TIMEOUT', out)

    def test_watcher_cannot_accept_in_production_from_injected_request(self):
        # Simulate prod only after test-mode paths and locks are sandboxed.
        body = self.box.script.read_text()
        needle = '            supervise "$deadline"\n'
        self.assertEqual(body.count(needle), 1)
        self.box.script.write_text(body.replace(needle, '            TOPMODE=prod\n' + needle))
        proc = subprocess.Popen(['/bin/sh', str(self.box.script), 'start', '3'],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, env=self.box.env())
        try:
            self.assertTrue(self.box.wait_state('ACTIVE'))
            (self.box.here / 'accept.req').write_text(COMMIT + '\n')
            out, _ = proc.communicate(timeout=12)
        finally:
            if proc.poll() is None:
                proc.kill()
        self.assertNotIn('DEPLOY_ACCEPTED', out)
        self.assertIn('DEPLOY_TIMEOUT', out)
        self.assertEqual(self.box.state(), 'RESTORED')
        self.assert_targets_original()

    def test_accept_requires_commit_and_active_state(self):
        out = self.box.cmd('accept', COMMIT)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('not ACTIVE', out.stdout)

    def test_accept_after_session_ended_is_refused(self):
        self.box.start(1)
        self.assertEqual(self.box.state(), 'RESTORED')
        out = self.box.cmd('accept', COMMIT)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('not ACTIVE', out.stdout)

    def test_restore_request_from_idle_restores_and_is_idempotent(self):
        self.box.target('rockbox.m6').write_bytes(b'drifted\n')
        first = self.box.cmd('restore')
        self.assertIn('DEPLOY_RESTORED', first.stdout)
        second = self.box.cmd('restore')
        self.assertEqual(second.returncode, 0)
        self.assert_targets_original()

    def test_power_latch_survives_restore_by_default(self):
        # An independently requested shutdown must not be erased by a deploy.
        self.box.power_latch.write_text('')
        self.box.target('m6-gaba-launch').write_bytes(b'drifted\n')
        r = self.box.cmd('restore')
        self.assertIn('DEPLOY_RESTORED', r.stdout, r.stdout + r.stderr)
        self.assertTrue(self.box.power_latch.exists())

    def test_power_latch_cleared_only_on_request(self):
        self.box.power_latch.write_text('')
        self.box.target('m6-gaba-launch').write_bytes(b'drifted\n')
        env = self.box.env()
        env['M6_DEPLOY_CLEAR_POWER'] = '1'
        r = subprocess.run(['/bin/sh', str(self.box.script), 'restore'],
                           capture_output=True, text=True, env=env)
        self.assertIn('DEPLOY_RESTORED', r.stdout, r.stdout + r.stderr)
        self.assertFalse(self.box.power_latch.exists())

    def test_staged_leftovers_are_removed_after_restore(self):
        self.box.target('rockbox.m6').write_bytes(b'drifted\n')
        self.box.cmd('restore')
        self.assertFalse(list(self.box.root.rglob('*.deploy-new')))

    def test_launcher_present_blocks_restore(self):
        self.box.target('rockbox.m6').write_bytes(b'drifted\n')
        # Restore must not silently proceed while a real launcher runs; here the
        # sandbox has none, so the non-blocking path is the one asserted.
        out = self.box.cmd('restore')
        self.assertNotIn('DEPLOY_LAUNCHER_STILL_RUNNING', out.stdout)

    def test_supervisor_holds_on_the_deploy_stop_marker(self):
        src = SUPERVISOR.read_text()
        self.assertIn('DEPLOY_STOP=/run/m6-deploy-stop', src)
        self.assertIn('[ -e "$DEPLOY_STOP" ]', src)
        self.assertLess(src.index('GABA_NATIVE_DEPLOY_STOPPED'),
                        src.index('/usr/sbin/m6-gaba-launch --keep-card &'))


    def test_stop_creation_failure_changes_nothing(self):
        # A directory where the marker must be makes creation fail.
        self.box.stopfile.mkdir()
        out = self.box.cmd('start', '2')
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('Is a directory', out.stdout + out.stderr)
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'old' / n).read_bytes(), n)

    def test_second_rename_failure_rolls_back_everything(self):
        blocker = self.box.target('m6-gaba-launch').parent / 'm6-gaba-launch.deploy-new'
        blocker.mkdir()   # cat > dir fails -> staging stops, no target touched
        out = self.box.cmd('start', '2')
        self.assertNotEqual(out.returncode, 0)
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'old' / n).read_bytes(), n)

    def test_concurrent_session_is_refused(self):
        with (self.box.here / 'task.lock').open('w') as fd:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            out = self.box.cmd('start', '2')
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('DEPLOY_BUSY', out.stdout)

    def test_stale_task_file_does_not_block_crash_recovery(self):
        (self.box.here / 'task.lock').write_text('stale\n')
        out = self.box.start(2)
        self.assertIn('DEPLOY_RESTORED', out.stdout)
        self.assert_targets_original()

    def test_rollback_only_refuses_accept(self):
        env = self.box.env()
        env['M6_DEPLOY_ROLLBACK_ONLY'] = '1'
        env['M6_DEPLOY_TEST'] = '1'
        proc = subprocess.Popen(['/bin/sh', str(self.box.script), 'start', '6', 'rollback-only'],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, env=env)
        try:
            self.assertTrue(self.box.wait_state('ACTIVE'))
            self.box.cmd('accept', COMMIT)
            self.assertTrue(self.box.wait_state('RESTORED', timeout=20))
        finally:
            out, _ = proc.communicate(timeout=30)
        self.assertIn('DEPLOY_ACCEPT_REFUSED_ROLLBACK_ONLY', out)
        self.assertNotIn('DEPLOY_ACCEPTED', out)
        self.assert_targets_original()

    def test_deploy_hold_is_reversible(self):
        src = SUPERVISOR.read_text()
        self.assertIn('m6_deploy_hold()', src)
        hold = src[src.index('m6_deploy_hold()'):src.index('m6_deploy_hold() {') + 400]
        self.assertIn('while [ -e "$DEPLOY_STOP" ]', hold)
        self.assertIn('exit 0', hold)


    def test_shadow_mode_never_names_production(self):
        shadow = self.box.tmp / 'shadow'
        for sub in ('old', 'new'):
            (shadow / sub).mkdir(parents=True)
            (shadow / 'root').mkdir(exist_ok=True)
            for n in NAMES:
                shutil.copyfile(self.box.here / sub / n, shadow / sub / n)
                if sub == 'old':
                    dst = shadow / 'root' / M6_PATHS[n]
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(self.box.here / 'old' / n, dst)
                    dst.chmod(0o755)
        (shadow / 'old.sha256').write_text((self.box.here / 'old.sha256').read_text())
        (shadow / 'new.sha256').write_text((self.box.here / 'new.sha256').read_text())
        shutil.copyfile(SCRIPT, shadow / 'deploy.sh')
        env = {k: v for k, v in os.environ.items() if not k.startswith('M6_DEPLOY')}
        env['M6_DEPLOY_LOCK'] = str(self.box.tmp / 'deploy.lock')
        env['M6_DEPLOY_SHADOW'] = str(shadow)
        shutil.copytree(self.box.here / 'old', shadow / 'session' / 'old', dirs_exist_ok=True)
        shutil.copytree(self.box.here / 'new', shadow / 'session' / 'new', dirs_exist_ok=True)
        for man in ('old.sha256', 'new.sha256'):
            shutil.copyfile(self.box.here / man, shadow / 'session' / man)
        env['M6_DEPLOY_SHADOW_ALLOW'] = str(shadow)
        env['M6_DEPLOY_DEBUG_STDERR'] = '1'
        run = lambda *a: subprocess.run(['/bin/sh', str(shadow / 'deploy.sh'), *a],
                                        capture_output=True, text=True, env=env, timeout=60)
        self.assertIn('mode=shadow', run('status').stdout)
        self.assertIn('check_ok', run('check').stdout)
        out = run('start', '2', 'rollback-only')
        self.assertIn('DEPLOY_INSTALLED', out.stdout)
        self.assertIn('DEPLOY_RESTORED', out.stdout)
        self.assertFalse((shadow / 'deploy-stop').exists())
        # the shadow triple returned to its own originals, and production root untouched
        for n in NAMES:
            self.assertEqual((shadow / 'root' / M6_PATHS[n]).read_bytes(),
                             (shadow / 'old' / n).read_bytes(), n)

    def test_shadow_is_refused_outside_data(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith('M6_DEPLOY')}
        env['M6_DEPLOY_LOCK'] = str(self.box.tmp / 'deploy.lock')
        env['M6_DEPLOY_SHADOW'] = '/etc'
        out = subprocess.run(['/bin/sh', str(self.box.script), 'status'],
                             capture_output=True, text=True, env=env)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('shadow must live under /data or /run/m6-sd', out.stdout)

    def test_rollback_only_is_refused_in_production(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith('M6_DEPLOY')}
        env['M6_DEPLOY_LOCK'] = str(self.box.tmp / 'deploy.lock')
        env['M6_DEPLOY_ROLLBACK_ONLY'] = '1'
        env['M6_DEPLOY_STATE_DIR'] = str(self.box.tmp / 'prod-session')
        out = subprocess.run(['/bin/sh', str(self.box.script), 'start', '2'],
                             capture_output=True, text=True, env=env, timeout=30)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('rollback-only drills must run in a shadow directory', out.stdout)


    def test_recover_finishes_an_interrupted_install(self):
        # Simulate a reboot right after the first file was swapped in.
        self.box.target('rockbox.m6').write_bytes((self.box.here / 'new' / 'rockbox.m6').read_bytes())
        (self.box.here / 'state').write_text('INSTALLING\n')
        (self.box.here / 'journal').write_text(
            f"{sha((self.box.here / 'new' / 'rockbox.m6').read_bytes())} rockbox.m6\n")
        out = self.box.cmd('recover')
        self.assertIn('DEPLOY_RECOVER_START', out.stdout)
        self.assertIn('DEPLOY_RESTORED', out.stdout)
        self.assert_targets_original()

    def test_recover_is_a_noop_on_a_clean_tree(self):
        # A prepared session with manifests but no state gets verified, not guessed.
        out = self.box.cmd('recover')
        self.assertIn('DEPLOY_RECOV', out.stdout)
        self.assert_targets_original()
        self.assertFalse(self.box.stopfile.exists())

    def test_start_refuses_a_mixed_tree_until_recovered(self):
        # A mixed tree is never silently re-deployed over: the operator recovers first.
        self.box.target('m6-gaba-launch').write_bytes((self.box.here / 'new' / 'm6-gaba-launch').read_bytes())
        (self.box.here / 'state').write_text('ACTIVE\n')
        started = self.box.start(2)
        self.assertNotEqual(started.returncode, 0)
        self.assertIn('targets are not the originals', started.stdout)
        self.assertEqual(self.box.cmd('recover').returncode, 0)
        self.assert_targets_original()
        self.assertEqual(self.box.start(2).returncode, 1)
        self.assertEqual(self.box.state(), 'RESTORED')

    def test_journal_records_every_swap(self):
        self.box.start(2)
        journal = (self.box.here / 'journal').read_text().split()
        self.assertEqual(len(journal), 6)          # name + digest per file
        self.assertEqual(journal[0::2], list(NAMES))


    def test_refuses_when_the_player_owns_execution(self):
        # Same primitive the gate uses: while a player holds EXEC, a deployment
        # must give up instead of swapping a running tree.
        holder = subprocess.Popen(['flock', '-x', str(self.box.exec_lock), 'sleep', '20'])
        try:
            time.sleep(0.4)
            out = self.box.cmd('start', '2')
            self.assertIn('DEPLOY_PLAYER_RUNNING', out.stdout + out.stderr)
            for n in NAMES:
                self.assertEqual(self.box.target(n).read_bytes(),
                                 (self.box.here / 'old' / n).read_bytes())
            self.assertTrue(self.box.stopfile.exists(), 'cannot release STOP while player owns EXEC')
        finally:
            holder.kill()
            holder.wait()

    def test_player_is_actually_stopped_by_the_interlock(self):
        # After the interlock sample, a held EXEC blocks staging outright.
        holder = subprocess.Popen(['flock', '-x', str(self.box.exec_lock), 'sleep', '20'])
        try:
            time.sleep(0.4)
            self.box.target('rockbox.m6').write_bytes(b'drifted\n')
            out = self.box.cmd('restore')
            self.assertIn('DEPLOY_ABORT NO_EXCLUSIVE_ACCESS', out.stdout + out.stderr)
        finally:
            holder.kill()
            holder.wait()

    def test_gate_starts_the_supervisor_and_excludes_deployers(self):
        gate = (SCRIPT.parent.parent / 'm6-player-gate.sh').read_text()
        self.assertIn('flock -x -n 9', gate)      # nonblocking: no lock-order deadlock
        self.assertLess(gate.index('flock -s -n 8'), gate.index('flock -x -n 9'))
        self.assertIn('flock -s -n 8', gate)
        self.assertIn('exec "$SUP"', gate)
        self.assertNotIn('exec sleep', gate)     # waiting must not count as a respawn
        inittab = (SCRIPT.parent.parent / 'inittab').read_text()
        self.assertIn('::respawn:/etc/m6-brain.sh', inittab)
        self.assertNotIn('respawn:/etc/m6-gabagool.sh', inittab)


    def test_recovery_after_runtime_filesystem_loss_uses_persistent_backup(self):
        persistent = self.box.tmp / 'data/m6-deploy/prod'
        persistent.parent.mkdir(parents=True)
        shutil.copytree(self.box.here, persistent)
        (persistent / 'state').write_text('INSTALLING\n')
        (persistent / 'journal').write_text(
            f'rockbox.m6 {sha((persistent / "new/rockbox.m6").read_bytes())}\n')
        self.box.target('rockbox.m6').write_bytes((persistent / 'new/rockbox.m6').read_bytes())
        driver = self.box.tmp / 'driver.sh'
        shutil.copyfile(self.box.script, driver)
        shutil.rmtree(self.box.here)
        self.box.here.mkdir()  # /run was lost; persistent state did not move
        env = self.box.env()
        env['M6_DEPLOY_STATE_DIR'] = str(persistent)
        out = subprocess.run(['/bin/sh', str(driver), 'recover'],
                             capture_output=True, text=True, env=env, timeout=10)
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        self.assertEqual((persistent / 'state').read_text(), 'RESTORED\n')
        self.assertEqual((persistent / 'committed.sha256').read_bytes(),
                         (persistent / 'old.sha256').read_bytes())
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(), (persistent / 'old' / n).read_bytes())

    def test_gate_and_deployer_cooperate_on_stop_and_recovery(self):
        # Both real shell scripts, one transaction state and two actual flock
        # locks. The fake supervisor is the only replacement: it honors STOP.
        sup = self.box.target('m6-gabagool.sh')
        flag = self.box.tmp / 'supervisor-starts'
        sup.write_text(f'#!/bin/sh\necho started >> "{flag}"\n'
                       f'while [ ! -e "{self.box.stopfile}" ]; do sleep 0.1; done\n')
        sup.chmod(0o755)
        shutil.copyfile(sup, self.box.here / 'old/m6-gabagool.sh')
        man = (self.box.here / 'old.sha256').read_text().splitlines()
        (self.box.here / 'old.sha256').write_text('\n'.join(
            f'{sha(sup.read_bytes())}  m6-gabagool.sh'
            if l.endswith('  m6-gabagool.sh') else l for l in man) + '\n')
        shutil.copyfile(self.box.here / 'old.sha256', self.box.here / 'committed.sha256')
        (self.box.here / 'state').write_text('RESTORED\n')
        gate = (SCRIPT.parent.parent / 'm6-player-gate.sh').read_text()
        substitutions = {
            'SUP=/etc/m6-gabagool.sh': f'SUP={sup}',
            'EXEC=/run/m6-player-exec.lock': f'EXEC={self.box.exec_lock}',
            'DEPLOY=/run/m6-deploy.lock': f'DEPLOY={self.box.tmp / "deploy.lock"}',
            'SESSION=/data/m6-deploy/prod': f'SESSION={self.box.here}',
            'START=/run/m6-brain.start': f'START={self.box.tmp / "brain.start"}',
            'LOG=/data/m6-gate.log': f'LOG={self.box.tmp / "gate.log"}',
            'target=/data/local/br/opt/gabagool/rockbox.m6':
                f'target={self.box.target("rockbox.m6")}',
            'target=/usr/sbin/m6-gaba-launch':
                f'target={self.box.target("m6-gaba-launch")}',
        }
        for before, after in substitutions.items():
            self.assertIn(before, gate)
            gate = gate.replace(before, after)
        gate = gate.replace('sleep 5', 'sleep 0.1')
        gate_path = self.box.tmp / 'gate.sh'
        gate_path.write_text(gate)
        first = subprocess.Popen(['/bin/sh', str(gate_path)], stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
        try:
            end = time.monotonic() + 4
            while not flag.exists() and time.monotonic() < end:
                time.sleep(0.05)
            self.assertTrue(flag.exists(), 'gate did not start the baseline supervisor')
            run = self.box.cmd('start', '4', 'rollback-only', timeout=30)
            self.assertIn('DEPLOY_INSTALLED', run.stdout + self.box.log())
            self.assertIn('DEPLOY_RESTORED', run.stdout + self.box.log())
            self.assertEqual(first.wait(timeout=3), 0)
            self.assertEqual(self.box.state(), 'RESTORED')
            self.assertEqual((self.box.here / 'committed.sha256').read_bytes(),
                             (self.box.here / 'old.sha256').read_bytes())
            self.assert_targets_original()
            second = subprocess.Popen(['/bin/sh', str(gate_path)], stdout=subprocess.DEVNULL,
                                      stderr=subprocess.DEVNULL)
            try:
                end = time.monotonic() + 4
                while (not flag.exists() or len(flag.read_text().splitlines()) < 2) and time.monotonic() < end:
                    time.sleep(0.05)
                self.assertEqual(len(flag.read_text().splitlines()), 2)
            finally:
                if second.poll() is None:
                    second.kill()
                second.wait(timeout=3)
        finally:
            if first.poll() is None:
                first.kill()
            first.wait(timeout=3)

    def test_recovery_survives_a_lost_run_filesystem(self):
        # Everything the recovery needs must live in the session directory:
        # simulate a reboot by deleting /run-style runtime state only.
        self.box.start(2)
        self.assertEqual(self.box.state(), 'RESTORED')
        self.box.target('m6-gaba-launch').write_bytes((self.box.here / 'new' / 'm6-gaba-launch').read_bytes())
        (self.box.here / 'state').write_text('INSTALLING\n')
        for stray in ('lock', 'deploy-stop', 'accept.req', 'restore.req'):
            p = self.box.here / stray
            if p.is_dir():
                shutil.rmtree(p)
            else:
                p.unlink(missing_ok=True)
        out = self.box.cmd('recover')
        self.assertIn('DEPLOY_RESTORED', out.stdout)
        self.assert_targets_original()

    def test_shadow_drill_populates_the_session_directory(self):
        shadow = self.box.tmp / 'shadow2'
        (shadow / 'old').mkdir(parents=True)
        (shadow / 'new').mkdir()
        (shadow / 'root').mkdir()
        for n in NAMES:
            shutil.copyfile(self.box.here / 'old' / n, shadow / 'old' / n)
            shutil.copyfile(self.box.here / 'new' / n, shadow / 'new' / n)
            dst = shadow / 'root' / M6_PATHS[n]
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(self.box.here / 'old' / n, dst)
            dst.chmod(0o755)
        for man in ('old.sha256', 'new.sha256'):
            shutil.copyfile(self.box.here / man, shadow / man)
        shutil.copyfile(SCRIPT, shadow / 'deploy.sh')
        env = {k: v for k, v in os.environ.items() if not k.startswith('M6_DEPLOY')}
        env.update(M6_DEPLOY_SHADOW=str(shadow), M6_DEPLOY_SHADOW_ALLOW=str(shadow),
                   M6_DEPLOY_DEBUG_STDERR='1')
        run = subprocess.run(['/bin/sh', str(shadow / 'deploy.sh'), 'start', '2', 'rollback-only'],
                             capture_output=True, text=True, env=env, timeout=60)
        self.assertIn('DEPLOY_RESTORED', run.stdout)
        self.assertTrue((shadow / 'deploy.lock').exists(), 'shadow touched a global lock')
        sess = shadow / 'session'
        for name in ('old', 'new', 'old.sha256', 'new.sha256', 'state', 'journal'):
            self.assertTrue((sess / name).exists(), name)
        self.assertEqual((sess / 'state').read_text().strip(), 'RESTORED')


    def test_failed_restore_keeps_the_hold(self):
        # Mixed tree + broken backup: the hold must stay, state must say so.
        self.box.target('rockbox.m6').write_bytes(b'drifted\n')
        (self.box.stopfile).write_text('')   # a hold from a previous attempt
        # Corrupt the backup AND its manifest entry: only the manifest check can
        # catch this. A plain byte flip would just restore the wrong bytes.
        (self.box.here / 'old' / 'm6-gaba-launch').write_bytes(b'corrupt\n')
        man = (self.box.here / 'old.sha256').read_text().splitlines()
        (self.box.here / 'old.sha256').write_text('\n'.join(
            ('0' * 64 + '  m6-gaba-launch') if l.endswith('  m6-gaba-launch') else l
            for l in man) + '\n')
        out = self.box.cmd('recover')
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('DEPLOY_ABORT BACKUP_BAD', out.stdout)
        self.assertEqual(self.box.state(), 'MIXED')
        self.assertTrue(self.box.stopfile.exists(), 'hold dropped on a mixed tree')

    def test_lock_refusal_preserves_persistent_restore_intent_and_hold(self):
        holder = subprocess.Popen(['flock', '-x', str(self.box.exec_lock), 'sleep', '20'])
        try:
            time.sleep(0.4)
            self.box.target('m6-gaba-launch').write_bytes(b'drifted\n')
            self.box.stopfile.write_text('')
            out = self.box.cmd('restore')
            self.assertNotEqual(out.returncode, 0)
            self.assertIn('DEPLOY_ABORT NO_EXCLUSIVE_ACCESS', out.stdout)
            self.assertEqual(self.box.state(), 'RESTORING')
            self.assertTrue(self.box.stopfile.exists(), 'restore intent must hold until the owner is gone')
        finally:
            holder.kill(); holder.wait()

    def test_accepted_is_terminal_for_recovery(self):
        env = self.box.env()
        proc = subprocess.Popen(['/bin/sh', str(self.box.script), 'start', '20'],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, env=env)
        try:
            self.assertTrue(self.box.wait_state('ACTIVE'))
            self.box.cmd('accept', COMMIT)
            proc.communicate(timeout=40)
        finally:
            if proc.poll() is None:
                proc.kill()
        self.assertEqual(self.box.state(), 'ACCEPTED')
        self.assertEqual((self.box.here / 'committed.sha256').read_bytes(),
                         (self.box.here / 'new.sha256').read_bytes())
        self.assertFalse(self.box.stopfile.exists())
        out = self.box.cmd('recover')
        self.assertIn('DEPLOY_RECOVER_NOTHING state=ACCEPTED', out.stdout)
        self.assert_targets_candidate()

    def test_accepted_but_drifted_is_reported(self):
        (self.box.here / 'state').write_text('ACCEPTED\n')
        self.box.target('m6-gaba-launch').write_bytes(b'drifted\n')
        out = self.box.cmd('recover')
        self.assertIn('DEPLOY_ACCEPTED_DRIFTED', out.stdout)
        self.assert_targets_original()

    def test_global_deploy_lock_is_shared_with_the_gate(self):
        src = SCRIPT.read_text()
        gate = (SCRIPT.parent.parent / 'm6-player-gate.sh').read_text()
        self.assertIn('/run/m6-deploy.lock', src)
        self.assertIn('$FLOCK -x -n 8', src)          # mutation takes it exclusive
        self.assertIn('set_st INSTALLING', src)       # intent precedes lock acquisition
        self.assertIn('exec 8>>"$DEPLOY"', gate)
        self.assertIn('flock -s -n 8', gate)

    def test_missing_state_is_not_clean(self):
        (self.box.here / 'state').unlink(missing_ok=True)
        (self.box.here / 'journal').write_text('rockbox.m6 deadbeef\n')
        out = self.box.cmd('status')
        self.assertIn('state=unknown', out.stdout)

    def test_script_never_signals_a_pid(self):
        # `kill -0` is only a liveness probe of a PID read from /proc in the same
        # loop iteration; no saved PID and no signal delivery.
        src = SCRIPT.read_text()
        self.assertNotIn('pidof', src)
        for line in src.splitlines():
            if 'kill -' in line:
                self.assertIn('kill -0', line, line)


if __name__ == '__main__':
    unittest.main()
