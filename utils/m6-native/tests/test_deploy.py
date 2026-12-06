#!/usr/bin/env python3
"""Sandbox the device deploy script. No root, no device paths, no player."""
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
NAMES = ('rockbox.m6', 'm6-gaba-launch', 'm6-gabagool.sh')
COMMIT = 'a' * 40


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Sandbox:
    def __init__(self, install_candidate=True, break_backup=None):
        self.tmp = Path(tempfile.mkdtemp(dir=os.environ.get('TMPDIR'), prefix='m6-deploy-'))
        self.run_dir = self.tmp / 'run'
        self.inst = self.tmp / 'installed'
        for p in (self.run_dir / 'old', self.run_dir / 'new', self.inst, self.tmp / 'bin'):
            p.mkdir(parents=True)
        shutil.copy(SCRIPT, self.run_dir / 'deploy.sh')
        old, new = [], []
        for i, name in enumerate(NAMES):
            target = self.inst / name
            target.write_bytes(f'old-{name}-{i}\n'.encode())
            (self.run_dir / 'old' / name).write_bytes(target.read_bytes())
            cand = f'new-{name}-{i}\n'.encode()
            (self.run_dir / 'new' / name).write_bytes(cand)
            old.append(f'{sha(target.read_bytes())}  {target}')
            new.append(f'{sha(cand)}  {target}')
        if break_backup:
            (self.run_dir / 'old' / break_backup).write_bytes(b'corrupt\n')
        (self.run_dir / 'old.sha256').write_text('\n'.join(old) + '\n')
        (self.run_dir / 'new.sha256').write_text('\n'.join(new) + '\n')
        self.commit = COMMIT
        (self.run_dir / 'commit').write_text(COMMIT + '\n')
        stub = self.tmp / 'bin' / 'pidof'
        stub.write_text('#!/bin/sh\nexit 0\n')
        stub.chmod(0o755)

    def install(self, which='new'):
        for n in NAMES:
            shutil.copy(self.run_dir / which / n, self.inst / n)

    def run(self, *args, timeout=30):
        env = dict(os.environ, M6_DEPLOY_POLL="0.1", M6_DEPLOY_TEST="1",
                   PATH=f"{self.tmp / 'bin'}:{os.environ['PATH']}")
        return subprocess.run(['/bin/sh', str(self.run_dir / 'deploy.sh'), *args],
                              capture_output=True, text=True, timeout=timeout, env=env)

    def check_backup(self):
        out = subprocess.run(['/bin/sh', '-c', 'here=$1; . /dev/stdin <<EOF\n$(sed -n "/^hash()/,/^}/p;/^matches()/,/^}/p;/^backups_ok()/,/^}/p" "$1/deploy.sh")\nEOF\nbackups_ok && echo OK || echo BAD',
                             'x', str(self.run_dir)], capture_output=True, text=True)
        return out.stdout + out.stderr

    def read(self, name):
        return (self.inst / name).read_bytes()

    def log(self):
        p = self.run_dir / 'watchdog.log'
        return p.read_text() if p.exists() else ''

    def cleanup(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


class DeployTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()

    def tearDown(self):
        self.box.cleanup()

    def test_check_reports_manifest_and_state_without_touching_files(self):
        out = self.box.run('check')
        self.assertEqual(out.returncode, 0, out.stdout + out.stderr)
        self.assertIn('check_ok', out.stdout)
        self.assertIn('check_installed=original', out.stdout)
        self.assertFalse((self.box.run_dir / 'stop').exists())

    def test_manifest_must_have_three_unique_paths(self):
        (self.box.run_dir / 'new.sha256').write_text(
            (self.box.run_dir / 'new.sha256').read_text().splitlines()[0] + '\n')
        self.assertIn('DEPLOY_MANIFEST_BAD', self.box.run('arm', '2').stdout)

    def test_corrupt_backup_refuses_to_arm(self):
        box = Sandbox(break_backup='m6-gaba-launch')
        try:
            out = box.run('arm', '2')
            self.assertIn('DEPLOY_BACKUP_BAD', out.stdout)
            self.assertFalse((box.run_dir / 'watchdog.pid').exists())
        finally:
            box.cleanup()

    def test_timeout_stops_player_and_restores_original(self):
        self.box.install('new')
        self.assertIn('ARMED', self.box.run('arm', '1').stdout)
        time.sleep(2.5)
        self.assertIn('DEPLOY_WATCHDOG_TIMEOUT', self.box.log())
        self.assertIn('DEPLOY_RESTORED', self.box.log())
        for n in NAMES:
            self.assertEqual(self.box.read(n), (self.box.run_dir / 'old' / n).read_bytes())

    def test_restore_creates_stop_marker_that_blocks_relaunch(self):
        self.box.install('new')
        out = self.box.run('restore')
        self.assertIn('DEPLOY_RESTORED', out.stdout, out.stderr)
        self.assertIn('DEPLOY_PLAYER_STOPPED', self.box.run('stop').stdout)
        self.assertIn('stop=yes', self.box.run('status').stdout)

    def test_restore_removes_power_latch(self):
        latch = self.box.run_dir / 'power'
        latch.write_text('')
        env = dict(os.environ, M6_POWER_LATCH=str(latch))
        subprocess.run(['/bin/sh', str(self.box.run_dir / 'deploy.sh'), 'restore'],
                       capture_output=True, text=True, env=env)
        self.assertFalse(latch.exists())

    def test_accept_requires_matching_hashes_and_commit(self):
        self.assertIn('DEPLOY_ACCEPT_HASH_MISMATCH',
                      self.box.run('accept', COMMIT).stdout)
        self.box.install('new')
        self.assertIn('DEPLOY_ACCEPT_COMMIT_MISMATCH',
                      self.box.run('accept', 'b' * 40).stdout)
        self.assertFalse((self.box.run_dir / 'accepted').exists())
        self.assertIn('DEPLOY_ACCEPTED', self.box.run('accept', COMMIT).stdout)

    def test_accept_after_restore_is_refused(self):
        self.box.install('new')
        self.assertEqual(self.box.run('accept', COMMIT).returncode, 0)
        out = self.box.run('restore')
        self.assertIn('DEPLOY_RESTORED', out.stdout, out.stderr)
        out = self.box.run('accept', COMMIT)
        self.assertIn('DEPLOY_ACCEPT_HASH_MISMATCH', out.stdout)

    def test_accepted_watchdog_still_verifies_hashes(self):
        self.box.install('new')
        self.box.run('arm', '30')
        self.box.run('accept', COMMIT)
        (self.box.inst / 'rockbox.m6').write_bytes(b'tampered\n')
        time.sleep(1.5)
        self.assertIn('DEPLOY_WATCHDOG_ACCEPTED_HASH_MISMATCH', self.box.log())
        for n in NAMES:
            self.assertEqual(self.box.read(n), (self.box.run_dir / 'old' / n).read_bytes())

    def test_tamper_before_accept_restores(self):
        self.box.install('new')
        self.box.run('arm', '30')
        (self.box.inst / 'm6-gaba-launch').write_bytes(b'tampered\n')
        time.sleep(1.5)
        for n in NAMES:
            self.assertEqual(self.box.read(n), (self.box.run_dir / 'old' / n).read_bytes())
        self.assertIn('DEPLOY_WATCHDOG_MISMATCH', self.box.log())

    def test_status_lists_markers(self):
        out = self.box.run('status').stdout
        self.assertIn('accepted=no', out)
        self.assertIn('hashes=original', out)
        self.assertIn('hashes=candidate-mismatch', out)


if __name__ == '__main__':
    unittest.main()
