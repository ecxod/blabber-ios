"""Exercise per-target archive settings without requiring macOS or credentials."""
import base64
import datetime as dt
import gzip
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import shutil
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('configure_signing', ROOT / 'Tools/configure_signing.py')
signing = importlib.util.module_from_spec(spec)
spec.loader.exec_module(signing)


class SigningConfigurationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name)
        self.original_directory = Path.cwd()
        self.addCleanup(os.chdir, self.original_directory)
        os.chdir(self.work)
        (self.work / 'SiskinIM.xcodeproj').mkdir()
        shutil.copyfile(ROOT / 'SiskinIM.xcodeproj/project.pbxproj', self.work / 'SiskinIM.xcodeproj/project.pbxproj')
        shutil.copyfile(ROOT / 'SiskinIM.entitlements', self.work / 'SiskinIM.entitlements')
        self.bundle = {'version': 1, 'team': signing.TEAM, 'p12': 'dGVzdA==', 'password': 'test',
                       'profiles': {key: base64.b64encode(key.encode()).decode() for key in signing.TARGETS}}
        self.bad_group = False
        self.bad_openpgp_group = False
        self.bad_identity = False
        self.development = False
        self.calls = []

    def fake_run(self, *args):
        self.calls.append(args)
        if args[1] == 'find-identity':
            return ('1) ' + 'A' * 40 + ' "Apple Distribution: Test (B7N29972VM)"\n').encode()
        if args[1] == 'cms':
            identifier = Path(args[-1]).read_text()
            ent = {'application-identifier': signing.TEAM + '.' + identifier,
                   'com.apple.security.application-groups': [] if self.bad_group else [signing.GROUP],
                   'keychain-access-groups': [signing.TEAM + ('.de.xmpp.blabber' if self.bad_openpgp_group else '.*')],
                   'aps-environment': 'production',
                   'com.apple.developer.usernotifications.communication': True}
            if self.bad_identity:
                ent['application-identifier'] = signing.TEAM + '.unrelated.app'
            return plistlib.dumps({'TeamIdentifier': [signing.TEAM], 'Entitlements': ent,
                'ExpirationDate': dt.datetime.now() + dt.timedelta(days=30),
                'UUID': 'UUID-' + identifier, **({'ProvisionedDevices': ['test']} if self.development else {})})
        return b''

    def configure(self):
        value = base64.b64encode(gzip.compress(json.dumps(self.bundle).encode())).decode()
        with patch.dict(os.environ, {'IOS_SIGNING_BUNDLE': value, 'RUNNER_TEMP': str(self.work),
                                      'GITHUB_ENV': str(self.work / 'env')}), \
             patch.object(signing, 'run', self.fake_run), patch.object(Path, 'home', return_value=self.work):
            signing.main()

    def test_extensions_get_individual_profiles_and_production_push(self):
        self.configure()
        text = (self.work / 'SiskinIM.xcodeproj/project.pbxproj').read_text()
        for identifier, config in signing.TARGETS.items():
            start = text.index(config + ' /* Release */ = {')
            settings = text[start:text.index('name = Release;', start)]
            self.assertIn('PROVISIONING_PROFILE_SPECIFIER = "UUID-' + identifier + '";', settings)
        self.assertEqual(text.count('PROVISIONING_PROFILE_SPECIFIER ='), 3)
        export = plistlib.loads((self.work / 'siskin-signing/ExportOptions.plist').read_bytes())
        self.assertEqual(export['method'], 'app-store-connect')
        self.assertEqual(export['signingCertificate'], 'A' * 40)
        self.assertEqual(export['provisioningProfiles'], {x: 'UUID-' + x for x in signing.TARGETS})
        ent = plistlib.loads((self.work / 'siskin-signing/distribution.entitlements').read_bytes())
        self.assertEqual(ent['aps-environment'], 'production')
        self.assertEqual(plistlib.loads((self.work / 'SiskinIM.entitlements').read_bytes())['aps-environment'], 'development')

    def test_rejects_another_team_before_importing_keys(self):
        self.bundle['team'] = 'OTHERTEAM'
        with self.assertRaisesRegex(SystemExit, 'team'):
            self.configure()
        self.assertEqual(self.calls, [])

    def test_rejects_profile_for_another_app(self):
        self.bad_identity = True
        with self.assertRaisesRegex(SystemExit, 'identity mismatch'):
            self.configure()

    def test_rejects_profile_without_shared_group(self):
        self.bad_group = True
        with self.assertRaisesRegex(SystemExit, 'Group missing'):
            self.configure()

    def test_rejects_profile_without_private_openpgp_group(self):
        self.bad_openpgp_group = True
        with self.assertRaisesRegex(SystemExit, 'OpenPGP Keychain group'):
            self.configure()

    def test_extensions_do_not_share_openpgp_private_keys(self):
        main = plistlib.loads((ROOT / 'SiskinIM.entitlements').read_bytes())
        group = '$(AppIdentifierPrefix)de.xmpp.blabber.openpgp'
        self.assertIn(group, main['keychain-access-groups'])
        info = plistlib.loads((ROOT / 'SiskinIM/Info.plist').read_bytes())
        self.assertEqual(info['OpenPGPKeychainAccessGroup'], group)
        for path in ['SiskinIM - Share/SiskinIM - Share.entitlements', 'NotificationService/NotificationService.entitlements']:
            extension = plistlib.loads((ROOT / path).read_bytes())
            self.assertNotIn(group, extension.get('keychain-access-groups', []))

    def test_rejects_device_profile(self):
        self.development = True
        with self.assertRaisesRegex(SystemExit, 'distribution type'):
            self.configure()


if __name__ == '__main__':
    unittest.main()
