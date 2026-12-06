#!/usr/bin/env python3
"""Execute the real M6 boot scripts against a disposable tree and real flock."""
import fcntl
import hashlib
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[1]


class BootGate(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=os.environ.get('TMPDIR'))
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for d in ('etc', 'run', 'data'):
            (self.root / d).mkdir()
        for name in ('m6-brain.sh', 'm6-player-gate.sh'):
            body = (SRC / name).read_text()
            for d in ('etc', 'run', 'data'):
                body = body.replace('/' + d + '/', str(self.root / d) + '/')
            if name == 'm6-player-gate.sh':
                body = body.replace('sleep 5', 'sleep 0.05')
            (self.root / 'etc' / name).write_text(body)
            (self.root / 'etc' / name).chmod(0o755)
        self.sup = self.root / 'etc/m6-gabagool.sh'
        self.started = self.root / 'started'
        self.sup.write_text(f'#!/bin/sh\necho start >> "{self.started}"\n')
        self.sup.chmod(0o755)
        self.old = self.root / 'etc/m6-gabagool.sh.lkg'
        self.old.write_text('trusted backup; never auto-restore\n')
        self.lock = self.root / 'run/m6-deploy.lock'
        self.session = self.root / 'run/m6-session/prod'
        self.session.mkdir(parents=True)
        (self.session / 'state').write_text('RESTORED\n')
        self.hashes = {p: hashlib.sha256(p.read_bytes()).hexdigest()
                       for p in (self.sup, self.old)}

    def start(self):
        with (self.root / 'stderr').open('ab') as err:
            p = subprocess.Popen(['/bin/sh', str(self.root / 'etc/m6-brain.sh')],
                                 stdout=subprocess.DEVNULL, stderr=err)
        self.addCleanup(lambda: self.stop(p))
        return p

    @staticmethod
    def stop(p):
        if p.poll() is None:
            p.kill()
        p.communicate(timeout=3)

    def until(self, pred, timeout=3):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if pred():
                return
            time.sleep(0.02)
        self.fail('timed out waiting for a gate outcome: ' +
                  (self.root / 'stderr').read_text(errors='replace')[-400:])

    def verify_triple_untouched(self):
        for p, digest in self.hashes.items():
            self.assertEqual(hashlib.sha256(p.read_bytes()).hexdigest(), digest, str(p))

    def test_deploy_and_recovery_wait_do_not_respawn_or_count(self):
        with self.lock.open('w') as locked:
            fcntl.flock(locked, fcntl.LOCK_EX | fcntl.LOCK_NB)
            p = self.start()
            time.sleep(0.65)  # >10 complete 0.05-s gate retries
            self.assertIsNone(p.poll())
            self.assertFalse(self.started.exists())
            self.assertEqual((self.root / 'run/m6-brain.start').read_text().split()[0], 'gate')
            self.assertEqual((self.root / 'run/m6-brain.failures').read_text(), '')
            (self.session / 'state').write_text('INSTALLING\n')
        time.sleep(0.65)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        self.assertEqual((self.root / 'run/m6-brain.failures').read_text(), '')
        (self.session / 'state').write_text('RESTORED\n')
        self.until(lambda: self.started.exists())
        self.assertEqual(p.wait(timeout=3), 0)
        self.assertEqual((self.root / 'run/m6-brain.start').read_text().split()[0], 'supervisor')
        self.verify_triple_untouched()

    def test_four_fast_supervisor_exits_hold_without_rewriting_backup(self):
        for n in range(4):
            p = self.start()
            self.assertEqual(p.wait(timeout=3), 0)
        p = self.start()  # the previous (fourth) failure is recorded here
        hold = self.root / 'run/m6-super-hold'
        self.until(hold.exists)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.read_text().count('start\n') > 4)
        self.assertEqual(len((self.root / 'run/m6-brain.failures').read_text().splitlines()), 4)
        self.verify_triple_untouched()

    def test_four_gate_exits_hold_and_do_not_restore_supervisor(self):
        (self.root / 'etc/m6-player-gate.sh').write_text('#!/bin/sh\nexit 3\n')
        for _ in range(4):
            p = self.start()
            self.assertEqual(p.wait(timeout=3), 3)
        p = self.start()
        self.until((self.root / 'run/m6-super-hold').exists)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        self.verify_triple_untouched()

    def test_unwritable_crash_budget_fails_closed(self):
        (self.root / 'run/m6-brain.failures.tmp').mkdir()  # cannot redirect there
        p = self.start()
        self.until((self.root / 'run/m6-super-hold').exists)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        self.verify_triple_untouched()


if __name__ == '__main__':
    unittest.main()
