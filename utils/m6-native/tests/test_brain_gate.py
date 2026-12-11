#!/usr/bin/env python3
"""Execute the real M6 boot scripts against a disposable tree and real flock."""
import fcntl
import hashlib
import pathlib
import os
import shutil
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
        for d in ('etc', 'run', 'data', 'usr/sbin'):
            (self.root / d).mkdir(parents=True)
        for name in ('m6-brain.sh', 'm6-player-gate.sh'):
            body = (SRC / name).read_text()
            for d in ('etc', 'run', 'data', 'usr/sbin'):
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
        self.session = self.root / 'data/m6-deploy/prod'
        self.session.mkdir(parents=True)
        (self.session / 'state').write_text('RESTORED\n')
        self.player = self.root / 'data/local/br/opt/gabagool/rockbox.m6'
        self.player.parent.mkdir(parents=True)
        self.player.write_text('player baseline\n'); self.player.chmod(0o755)
        self.launcher = self.root / 'usr/sbin/m6-gaba-launch'
        self.launcher.write_text('launcher baseline\n'); self.launcher.chmod(0o755)
        targets = ((self.player, 'rockbox.m6'), (self.launcher, 'm6-gaba-launch'),
                   (self.sup, 'm6-gabagool.sh'))
        (self.session / 'committed.sha256').write_text(''.join(
            f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {name}\n'
            for p, name in targets))
        self.hashes = {p: hashlib.sha256(p.read_bytes()).hexdigest()
                       for p in (self.player, self.launcher, self.sup, self.old)}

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

    def test_missing_persistent_state_or_manifest_blocks_launch(self):
        self.session.rename(self.root / 'detached-session')
        p = self.start()
        time.sleep(0.25)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        self.assertEqual((self.root / 'run/m6-brain.failures').read_text(), '')
        (self.root / 'detached-session').rename(self.session)
        (self.session / 'committed.sha256').unlink()
        time.sleep(0.25)
        self.assertFalse(self.started.exists())
        self.verify_triple_untouched()

    def test_reboot_wipes_runtime_not_persistent_state(self):
        (self.session / 'state').write_text('INSTALLING\n')
        shutil.rmtree(self.root / 'run')
        (self.root / 'run').mkdir()
        p = self.start()
        time.sleep(0.25)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        (self.session / 'state').write_text('RESTORED\n')
        self.until(self.started.exists)
        self.assertEqual(p.wait(timeout=3), 0)
        self.verify_triple_untouched()

    def test_terminal_state_needs_matching_live_hashes(self):
        for state in ('RESTORED', 'ACCEPTED'):
            with self.subTest(state=state):
                (self.session / 'state').write_text(state + '\n')
                self.player.write_text('mixed candidate\n')
                p = self.start()
                time.sleep(0.25)
                self.assertIsNone(p.poll())
                self.assertFalse(self.started.exists())
                self.player.write_text('player baseline\n')
                self.until(self.started.exists)
                self.assertEqual(p.wait(timeout=3), 0)
                self.started.unlink()
        self.verify_triple_untouched()

    def test_gate_error_releases_locks_for_operator_recovery(self):
        (self.session / 'state').write_text('INSTALLING\n')
        p = self.start()
        self.until(lambda: (self.root / 'run/m6-brain.start').exists())
        (self.root / 'run/m6-brain.start.tmp').mkdir()
        (self.session / 'state').write_text('RESTORED\n')
        log = self.root / 'data/m6-gate.log'
        self.until(lambda: log.exists() and
                   'cannot mark supervisor start' in log.read_text())
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        for name in ('m6-deploy.lock', 'm6-player-exec.lock'):
            fd = (self.root / 'run' / name).open('a')
            self.addCleanup(fd.close)
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def test_unwritable_crash_budget_fails_closed(self):
        (self.root / 'run/m6-brain.failures.tmp').mkdir()  # cannot redirect there
        p = self.start()
        self.until((self.root / 'run/m6-super-hold').exists)
        self.assertIsNone(p.poll())
        self.assertFalse(self.started.exists())
        self.verify_triple_untouched()


class BootGuardTest(unittest.TestCase):
    """The 210 s guard must see the marker the supervisor actually writes."""

    def run_guard(self, ready=None, old_etc=None, old_run=None):
        d = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, d, True)
        (d / 'etc').mkdir()
        (d / 'run').mkdir()
        (d / 'boot_id').write_text('current-boot\n')
        if ready is not None:
            (d / 'ready').write_text(ready)
        if old_etc is not None:
            (d / 'etc/m6-boot-accepted').write_text(old_etc)
        if old_run is not None:
            (d / 'run/m6-boot-accepted').write_text(old_run)
        (d / 'etc/m6-gabagool-default').write_text('x')
        src = (SRC / 'm6-boot-guard.sh').read_text()
        src = src.replace('sleep 210', ':', 1).replace('/etc/', f'{d}/etc/')
        src = src.replace('/run/', f'{d}/run/')
        src = src.replace('/dev/console', '/dev/null')
        src = src.replace(' /.m6-gabagool-ready', f' {d}/ready')
        src = src.replace('/proc/sys/kernel/random/boot_id', f'{d}/boot_id')
        src = src.replace('exec /sbin/reboot -f', 'echo REBOOTED')
        r = subprocess.run(['/bin/sh', '-c', src], capture_output=True, text=True, timeout=10)
        kept = (d / 'etc/m6-gabagool-default').exists()
        return kept, 'REBOOTED' in r.stdout

    def test_current_boot_ready_keeps_default(self):
        self.assertEqual(self.run_guard('current-boot\n'), (True, False))

    def test_old_markers_cannot_accept_a_missing_current_boot(self):
        # Both legacy /etc and /run markers from a crash must not count.
        self.assertEqual(self.run_guard(old_etc='M6_GABAGOOL_READY_V1\n',
                                        old_run='M6_GABAGOOL_READY_V1\n'), (False, True))
        self.assertEqual(self.run_guard('previous-boot\n',
                                        old_etc='M6_GABAGOOL_READY_V1\n'), (False, True))

    def test_missing_or_corrupt_ready_disables_default(self):
        self.assertEqual(self.run_guard(), (False, True))
        self.assertEqual(self.run_guard(''), (False, True))
        self.assertEqual(self.run_guard('NOT_READY\n'), (False, True))


if __name__ == '__main__':
    unittest.main()
