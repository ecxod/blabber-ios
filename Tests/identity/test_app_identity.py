import json
from pathlib import Path
import plistlib
import shutil
import tempfile
import unittest
from Tools.check_app_identity import check_identity, ENTITLEMENTS

ROOT = Path(__file__).resolve().parents[2]


class AppIdentityTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        for name in ENTITLEMENTS + ['SiskinIM.xcodeproj/project.pbxproj', 'Shared/DeploymentPolicy.swift',
                                    'Backend/deploy/config.blabber.example.json']:
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, target)

    def test_current_source_identity_is_consistent(self):
        check_identity(self.root)

    def test_rejects_an_old_main_or_extension_bundle(self):
        p = self.root / 'SiskinIM.xcodeproj/project.pbxproj'
        p.write_text(p.read_text().replace('de.xmpp.blabber.NotificationService', 'de.xmpp.siskin.NotificationService'))
        with self.assertRaisesRegex(ValueError, 'Xcode targets'):
            check_identity(self.root)

    def test_rejects_an_old_app_group(self):
        p = self.root / ENTITLEMENTS[-1]
        info = plistlib.loads(p.read_bytes())
        info['com.apple.security.application-groups'] = ['group.de.xmpp.siskin.shared']
        p.write_bytes(plistlib.dumps(info))
        with self.assertRaisesRegex(ValueError, 'App Group'):
            check_identity(self.root)

    def test_rejects_an_old_keychain_group(self):
        p = self.root / ENTITLEMENTS[0]
        info = plistlib.loads(p.read_bytes())
        info['keychain-access-groups'].append('$(AppIdentifierPrefix)de.xmpp.siskin')
        p.write_bytes(plistlib.dumps(info))
        with self.assertRaisesRegex(ValueError, 'keychain group'):
            check_identity(self.root)

    def test_rejects_the_legacy_push_component(self):
        p = self.root / 'Shared/DeploymentPolicy.swift'
        p.write_text(p.read_text().replace('push-blabber.xmpp.de', 'push.xmpp.de'))
        with self.assertRaisesRegex(ValueError, 'dedicated push'):
            check_identity(self.root)

    def test_rejects_the_legacy_push_topic(self):
        p = self.root / 'Backend/deploy/config.blabber.example.json'
        info = json.loads(p.read_text())
        info['topic'] = 'de.xmpp.siskin'
        p.write_text(json.dumps(info))
        with self.assertRaisesRegex(ValueError, 'APNs topic'):
            check_identity(self.root)
