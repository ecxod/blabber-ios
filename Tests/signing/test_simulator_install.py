import plistlib
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from Tools.simulator_install import install_test_app, matching_install


class SimulatorInstallTests(unittest.TestCase):
    def test_timeout_recovers_once_then_requires_success(self):
        calls = []
        def run(command, **kwargs):
            calls.append(command[2] if command[0] == 'xcrun' else command[0])
            if command[:3] == ['xcrun', 'simctl', 'install'] and calls.count('install') == 1:
                raise subprocess.TimeoutExpired(command, 180)
            if 'get_app_container' in command:
                raise subprocess.CalledProcessError(1, command)
            return subprocess.CompletedProcess(command, 0)
        with patch('Tools.simulator_install.subprocess.run', side_effect=run):
            install_test_app('device', '/fake/test.app', 'test.bundle')
        self.assertEqual(calls, ['install', 'get_app_container', 'shutdown', 'boot', 'bootstatus', 'install'])

    def test_repeated_timeout_and_non_timeout_failure_are_fatal(self):
        def timed_out(command, **kwargs):
            if 'install' in command:
                raise subprocess.TimeoutExpired(command, 180)
            if 'get_app_container' in command:
                raise subprocess.CalledProcessError(1, command)
            return subprocess.CompletedProcess(command, 0)
        with patch('Tools.simulator_install.subprocess.run', side_effect=timed_out):
            with self.assertRaises(subprocess.TimeoutExpired):
                install_test_app('device', '/fake/test.app', 'test.bundle')
        with patch('Tools.simulator_install.subprocess.run', side_effect=subprocess.CalledProcessError(1, ['install'])) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                install_test_app('device', '/fake/test.app', 'test.bundle')
            self.assertEqual(run.call_count, 1)

    def test_already_installed_copy_requires_current_code_resources_and_signature(self):
        with tempfile.TemporaryDirectory() as root:
            source, installed = Path(root) / 'source', Path(root) / 'installed'
            for path in [source, installed]:
                path.mkdir()
                (path / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'Smoke'}))
                (path / 'Smoke').write_bytes(b'current binary')
                (path / 'message-search-index.sql').write_bytes(b'current schema')
                (path / 'audio.m4a').write_bytes(b'current audio')
            self.assertTrue(matching_install(source, installed))
            (installed / 'message-search-index.sql').write_bytes(b'old schema')
            self.assertFalse(matching_install(source, installed))
            (installed / 'message-search-index.sql').write_bytes(b'current schema')
            def run(command, **kwargs):
                if 'install' in command:
                    raise subprocess.TimeoutExpired(command, 180)
                return subprocess.CompletedProcess(command, 0, stdout=str(installed))
            with patch('Tools.simulator_install.subprocess.run', side_effect=run) as runner:
                install_test_app('device', source, 'test.bundle')
            self.assertTrue(any(call.args[0][0] == 'codesign' for call in runner.call_args_list))
            def invalid_signature(command, **kwargs):
                if 'install' in command:
                    raise subprocess.TimeoutExpired(command, 180)
                if command[0] == 'codesign':
                    raise subprocess.CalledProcessError(1, command)
                return subprocess.CompletedProcess(command, 0, stdout=str(installed))
            with patch('Tools.simulator_install.subprocess.run', side_effect=invalid_signature) as runner:
                with self.assertRaises(subprocess.CalledProcessError):
                    install_test_app('device', source, 'test.bundle')
                self.assertFalse(any('shutdown' in call.args[0] for call in runner.call_args_list))


if __name__ == '__main__':
    unittest.main()
