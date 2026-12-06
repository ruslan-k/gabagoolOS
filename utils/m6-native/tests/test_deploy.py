#!/usr/bin/env python3
"""Sandbox the device deploy script: root not needed, no device files touched."""
import os
import re
import shutil
import stat
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'utils/m6-native/deploy/deploy.sh'
TARGETS = ('player.bin', 'launcher.bin', 'supervisor.sh')


class DeploySandbox:
    def __init__(self):
        self.tmp = Path(tempfile.mkdtemp(dir=os.environ.get('TMPDIR'), prefix='m6-deploy-'))
        self.here = self.tmp / 'run'
        self.inst = self.tmp / 'installed'
        self.here.mkdir()
        self.inst.mkdir()
        shutil.copy(SCRIPT, self.here / 'deploy.sh')
        (self.here / 'deploy.sh').chmod(0o755)
        (self.here / 'old').mkdir()
        (self.here / 'new').mkdir()
        self.map = {}
        old_lines, new_lines = [], []
        for i, name in enumerate(TARGETS):
            target = self.inst / name
            target.write_bytes(f'old-{name}-{i}\n'.encode())
            (self.here / 'old' / name).write_bytes(target.read_bytes())
            candidate = f'new-{name}-{i}\n'.encode()
            (self.here / 'new' / name).write_bytes(candidate)
            old_lines.append(f'{self.sha(target)}  {target}')
            new_lines.append(f'{self.sha(self.here / "new" / name)}  {target}')
            self.map[name] = target
        (self.here / 'old.sha256').write_text('\n'.join(old_lines) + '\n')
        (self.here / 'new.sha256').write_text('\n'.join(new_lines) + '\n')

    @staticmethod
    def sha(path):
        import hashlib
        return hashlib.sha256(Path(path).read_bytes()).hexdigest()

    def replace_all(self, with_new=True):
        for name in TARGETS:
            src = self.here / ('new' if with_new else 'old') / name
            shutil.copy(src, self.map[name])

    def run(self, *args, timeout=20):
        env = dict(os.environ, M6_DEPLOY_POLL='0.1')
        return subprocess.run(['/bin/sh', str(self.here / 'deploy.sh'), *args],
                              capture_output=True, text=True, timeout=timeout, env=env)

    def installed(self):
        return {name: self.map[name].read_bytes() for name in TARGETS}

    def cleanup(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


class DeployTest(unittest.TestCase):
    def setUp(self):
        self.box = DeploySandbox()

    def tearDown(self):
        self.box.cleanup()

    def test_timeout_restores_original_bytes_and_modes(self):
        for name in TARGETS:
            self.box.map[name].chmod(0o755)
            (self.box.here / 'old' / name).chmod(0o755)
        self.box.replace_all()
        armed = self.box.run('arm', '1')
        self.assertIn('DEPLOY_WATCHDOG_ARMED', armed.stdout, armed.stderr)
        time.sleep(2.5)
        log = (self.box.here / 'watchdog.log').read_text()
        self.assertIn('DEPLOY_RESTORE', log)
        for name in TARGETS:
            self.assertEqual(self.box.map[name].read_bytes(),
                             (self.box.here / 'old' / name).read_bytes())
            self.assertEqual(stat.S_IMODE(self.box.map[name].stat().st_mode), 0o755)

    def test_accept_keeps_candidates(self):
        self.box.replace_all()
        self.assertIn('ARMED', self.box.run('arm', '3').stdout)
        self.assertIn('DEPLOY_ACCEPTED', self.box.run('accept').stdout)
        time.sleep(1.5)
        for name in TARGETS:
            self.assertEqual(self.box.map[name].read_bytes(),
                             (self.box.here / 'new' / name).read_bytes())

    def test_mismatch_triggers_immediate_restore(self):
        self.box.replace_all()
        self.box.run('arm', '30')
        self.box.map['player.bin'].write_bytes(b'tampered\n')
        time.sleep(1.5)
        for name in TARGETS:
            self.assertEqual(self.box.map[name].read_bytes(),
                             (self.box.here / 'old' / name).read_bytes())

    def test_restore_subcommand_matches_original(self):
        self.box.replace_all()
        out = self.box.run('restore')
        self.assertIn('DEPLOY_RESTORED', out.stdout, out.stderr)
        for name in TARGETS:
            self.assertEqual(self.box.map[name].read_bytes(),
                             (self.box.here / 'old' / name).read_bytes())

    def test_bad_manifest_is_refused(self):
        (self.box.here / 'old.sha256').write_text('')
        out = self.box.run('status')
        self.assertEqual(out.returncode, 1)
        self.assertIn('DEPLOY_MANIFEST_MISSING', out.stdout)

    def test_status_reports_hash_state(self):
        out = self.box.run('status').stdout
        self.assertIn('hashes=original', out)
        self.assertIn('hashes=candidate-mismatch', out)


if __name__ == '__main__':
    unittest.main()
