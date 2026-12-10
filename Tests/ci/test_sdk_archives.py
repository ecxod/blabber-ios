"""Exercise the Linux SDK archive cache with real zip files and no network."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]


class SDKArchiveTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.frameworks = self.root / 'Frameworks'
        self.frameworks.mkdir()
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        # A cache hit must not redownload anything. Also fails closed if a
        # modified archive unexpectedly triggers a download.
        (self.bin / 'curl').write_text('#!/bin/sh\nexit 37\n')
        (self.bin / 'curl').chmod(0o755)
        text = (ROOT / 'update-frameworks.sh').read_text()
        checksums = {
            'OpenSSL': 'ad34827d95048a4b16c66614428e6f077d9a9e4892b8cf2c9fa66ac7ac93f916',
            'WebRTC': 'ede2726a0540377b911bba845c2910704aee3203e0873550fda70783cc12daf1',
        }
        for name, old in checksums.items():
            archive = self.frameworks / (name + '.xcframework.zip')
            with zipfile.ZipFile(archive, 'w') as package:
                package.writestr(name + '.xcframework/Info.plist', 'test-' + name)
            text = text.replace(old, hashlib.sha256(archive.read_bytes()).hexdigest())
        (self.root / 'update-frameworks.sh').write_text(text)

    def run_download(self):
        return subprocess.run(['bash', 'update-frameworks.sh'], cwd=self.root,
                              env={**os.environ, 'PATH': str(self.bin) + ':' + os.environ['PATH']},
                              capture_output=True, text=True, timeout=15)

    def test_verified_archives_are_extracted_in_a_fresh_checkout(self):
        result = self.run_download()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for name in ('OpenSSL', 'WebRTC'):
            self.assertEqual((self.frameworks / (name + '.xcframework/Info.plist')).read_text(), 'test-' + name)

    def test_corrupt_cached_archive_cannot_reuse_an_old_framework(self):
        old = self.frameworks / 'OpenSSL.xcframework'
        old.mkdir()
        (old / 'Info.plist').write_text('stale-unverified-framework')
        (self.frameworks / 'OpenSSL.xcframework.zip').write_bytes(b'corrupt cache')
        result = self.run_download()
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(old.exists())


if __name__ == '__main__':
    unittest.main()
