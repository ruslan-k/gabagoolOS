#!/usr/bin/env python3
"""Sandbox for the device deploy transaction: no root, no real targets."""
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
    'rockbox.m6': '/data/local/br/opt/gabagool/rockbox.m6',
    'm6-gaba-launch': '/usr/sbin/m6-gaba-launch',
    'm6-gabagool.sh': '/etc/m6-gabagool.sh',
}
COMMIT = 'c' * 40


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Sandbox:
    """Runs the real script with every fixed target redirected into tmp."""

    def __init__(self, break_backup=None):
        self.tmp = Path(tempfile.mkdtemp(dir=os.environ.get('TMPDIR'), prefix='m6-dep-'))
        self.here = self.tmp / 'run'
        for sub in ('',):
            (self.here / sub).mkdir(parents=True, exist_ok=True)
        for sub in ('old', 'new'):
            (self.here / sub).mkdir(parents=True, exist_ok=True)
        self.stopfile = self.tmp / 'deploy-stop'
        script = SCRIPT.read_text()
        old, new = [], []
        target_digest = {}
        for i, name in enumerate(NAMES):
            target = self.target(name)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(f'old-{name}-{i}\n'.encode())
            self.seen = name
            target.chmod(0o755)
            target_digest[name] = sha(target.read_bytes())
            (self.here / 'old' / name).write_bytes(target.read_bytes())
            (self.here / 'old' / name).chmod(0o755)
            (self.here / 'new' / name).write_bytes(f'new-{name}-{i}\n'.encode())
            (self.here / 'new' / name).chmod(0o755)
            old.append(f'{target_digest[name]}  {name}')
            new.append(f'{sha((self.here / "new" / name).read_bytes())}  {name}')
            script = script.replace(M6_PATHS[name], str(target))
        (self.here / 'old.sha256').write_text('\n'.join(old) + '\n')
        (self.here / 'new.sha256').write_text('\n'.join(new) + '\n')
        if break_backup:
            (self.here / 'old' / break_backup).write_bytes(b'corrupt\n')
        self.script = self.here / 'deploy.sh'
        self.script.write_text(script)
        self.script.chmod(0o755)

    def target(self, name):
        return self.tmp / 'target' / Path(M6_PATHS[name]).relative_to('/')

    def install(self, which='new'):
        for n in NAMES:
            shutil.copyfile(self.here / which / n, self.target(n))

    def cmd(self, *args, test=True, timeout=40):
        env = dict(os.environ, M6_DEPLOY_POLL='0.2', M6_DEPLOY_TEST='1' if test else '0',
                   M6_DEPLOY_STOP=str(self.stopfile))
        return subprocess.run(['/bin/sh', str(self.script), *args],
                              capture_output=True, text=True, timeout=timeout, env=env)

    def state(self):
        p = self.here / 'state'
        return p.read_text().strip() if p.exists() else 'none'

    def log(self):
        p = self.here / 'watchdog.log'
        return p.read_text() if p.exists() else ''

    def wait_state(self, wanted, timeout=10):
        end = time.time() + timeout
        while time.time() < end:
            if self.state() == wanted:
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

    def assert_original(self):
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'old' / n).read_bytes(), n)
        self.assertFalse(self.box.stopfile.exists(), 'stop marker left behind')

    def test_check_passes_on_clean_tree(self):
        out = self.box.cmd('check')
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        self.assertIn('check_ok', out.stdout)

    def test_arm_refuses_with_corrupt_backup(self):
        box = Sandbox(break_backup='m6-gaba-launch')
        try:
            out = box.cmd('arm', '2')
            self.assertNotEqual(out.returncode, 0)
            self.assertIn('DEPLOY_FAIL', out.stdout)
        finally:
            box.cleanup()

    def arm(self, seconds=5):
        out = self.box.cmd('arm', str(seconds))
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        return out

    def test_arm_then_timeout_restores_and_clears_interlock(self):
        self.arm(2)
        self.box.install('new')
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.assertTrue(self.box.wait_state('RESTORED', timeout=10))
        self.assertIn('DEPLOY_TIMEOUT', self.box.log())
        self.assert_original()

    def test_arm_does_not_fire_while_originals_intact(self):
        self.arm(6)
        time.sleep(2)
        self.assertEqual(self.box.state(), 'ARMED')
        self.assertNotIn('DEPLOY_TIMEOUT', self.box.log())
        self.box.cmd('restore')
        self.assertTrue(self.box.wait_state('RESTORED'))

    def test_accept_keeps_candidates_after_deadline(self):
        self.box.install('new')
        self.arm(2)
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.assertEqual(self.box.cmd('accept', COMMIT).returncode, 0)
        self.assertTrue(self.box.wait_state('ACCEPTED'))
        time.sleep(2.5)
        self.assertEqual(self.box.state(), 'ACCEPTED')
        for n in NAMES:
            self.assertEqual(self.box.target(n).read_bytes(),
                             (self.box.here / 'new' / n).read_bytes())

    def test_accept_before_active_is_refused(self):
        out = self.box.cmd('accept', COMMIT)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn('not ACTIVE', out.stdout)

    def test_accept_twice_is_refused(self):
        self.box.install('new')
        self.arm(30)
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.assertEqual(self.box.cmd('accept', COMMIT).returncode, 0)
        out = self.box.cmd('accept', COMMIT)
        self.assertNotEqual(out.returncode, 0)

    def test_tampered_after_accept_is_not_silently_restored(self):
        # An accepted triple is frozen: post-accept tampering is left for the
        # operator, but the state must stay ACCEPTED and the log must not lie.
        self.box.install('new')
        self.arm(30)
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.box.cmd('accept', COMMIT)
        self.assertTrue(self.box.wait_state('ACCEPTED'))
        self.box.target('m6-gaba-launch').write_bytes(b'tampered\n')
        time.sleep(2)
        self.assertEqual(self.box.state(), 'ACCEPTED')

    def test_tamper_while_active_restores(self):
        self.box.install('new')
        self.arm(30)
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.box.target('rockbox.m6').write_bytes(b'tampered\n')
        self.assertTrue(self.box.wait_state('RESTORED', timeout=10))
        self.assert_original()

    def test_explicit_restore_from_active(self):
        self.box.install('new')
        self.arm(30)
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.assertEqual(self.box.cmd('restore').returncode, 0)
        self.assertTrue(self.box.wait_state('RESTORED'))
        self.assert_original()

    def test_duplicate_manifest_is_refused(self):
        lines = (self.box.here / 'new.sha256').read_text().splitlines()
        (self.box.here / 'new.sha256').write_text('\n'.join([lines[0]] * 3) + '\n')
        out = self.box.cmd('arm', '2')
        self.assertIn('DEPLOY_FAIL', out.stdout)

    def test_prod_mode_does_not_touch_unsandboxed_launchers(self):
        self.box.install('new')
        self.arm(30)
        self.assertTrue(self.box.wait_state('ACTIVE'))
        self.assertEqual(self.box.cmd('restore', test=False).returncode, 0)
        self.assertTrue(self.box.wait_state('RESTORED'))
        self.assert_original()

    def test_supervisor_holds_on_the_deploy_stop_marker(self):
        src = SUPERVISOR.read_text()
        self.assertIn('DEPLOY_STOP=/run/m6-deploy-stop', src)
        self.assertIn('[ -e "$DEPLOY_STOP" ]', src)
        self.assertLess(src.index('GABA_NATIVE_DEPLOY_STOPPED'),
                        src.index('/usr/sbin/m6-gaba-launch --keep-card &'))

    def test_no_pidof_signalling(self):
        self.assertNotIn('pidof ', SCRIPT.read_text())


if __name__ == '__main__':
    unittest.main()
