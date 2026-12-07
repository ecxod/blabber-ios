"""Validate IPA identity and authenticated API versus anonymous storage boundaries."""
import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
import zipfile
from unittest.mock import Mock, patch
from Tools.apple_build_validation import check_manifest, check_sdk_receipt, check_release_telemetry
from Tools.install_sdk_privacy import install_manifest

import httpx

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('upload_testflight', ROOT / 'Tools/upload_testflight.py')
upload = importlib.util.module_from_spec(spec)
spec.loader.exec_module(upload)


class UploadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'Siskin.ipa'

    def ipa(self, main='de.xmpp.blabber', extension_build='1'):
        with zipfile.ZipFile(self.path, 'w') as archive:
            entries = [('Payload/Siskin.app/Info.plist', main, '1'),
                       ('Payload/Siskin.app/PlugIns/Share.appex/Info.plist', 'de.xmpp.blabber.Share', extension_build),
                       ('Payload/Siskin.app/PlugIns/NotificationService.appex/Info.plist', 'de.xmpp.blabber.NotificationService', '1')]
            for path, identifier, build in entries:
                archive.writestr(path, plistlib.dumps({'CFBundleIdentifier': identifier,
                    'CFBundleVersion': build, 'CFBundleShortVersionString': '7.4.0', 'DTSDKName':'iphoneos26.2'}))
            for path, identifier, build in entries:
                archive.writestr(path.removesuffix('Info.plist') + 'PrivacyInfo.xcprivacy', (ROOT / 'Privacy/MainApp/PrivacyInfo.xcprivacy').read_bytes())
            for framework in ['OpenSSL','WebRTC','Shared']:
                archive.writestr('Payload/Siskin.app/Frameworks/' + framework + '.framework/PrivacyInfo.xcprivacy', (ROOT / 'Privacy' / framework / 'PrivacyInfo.xcprivacy').read_bytes())
            for sdk in ['OpenSSL','WebRTC']:
                archive.writestr('Signatures/' + sdk + '.xcframework-ios.signature', plistlib.dumps({
                    'signed': True, 'isSecureTimestamp': True,
                    'signatureType': 'AppleDeveloperProgram', 'signatureIdentifier':'B7N29972VM',
                    'certificates':[b'test certificate'],
                    'metadata': {'library': sdk + '.framework', 'platform': 'ios'}}))

    def test_release_refuses_reintroduced_sentry_bundle(self):
        for path in ['Payload/App.app/Frameworks/Sentry.framework/Sentry',
                     'Payload/App.app/Sentry_Sentry.bundle/PrivacyInfo.xcprivacy']:
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, 'Sentry'):
                check_release_telemetry('7.5.0', [path])
        check_release_telemetry('7.5.0', ['Frameworks/WebRTC.framework/WebRTC'])
        check_release_telemetry('7.4.0', ['Frameworks/Sentry.framework/Sentry'])

    def test_reads_matching_main_app_and_extensions(self):
        self.ipa()
        self.assertEqual(upload.ipa_metadata(self.path), ('7.4.0', '1'))

    def test_new_app_does_not_accept_the_old_app_binary(self):
        self.ipa(main='de.xmpp.siskin')
        with self.assertRaisesRegex(ValueError, 'de.xmpp.blabber'):
            upload.ipa_metadata(self.path)

    def test_rejects_sdk_18_before_upload(self):
        self.ipa()
        replacement = self.path.with_suffix('.new')
        with zipfile.ZipFile(self.path) as source, zipfile.ZipFile(replacement, 'w') as destination:
            for item in source.infolist():
                data = source.read(item)
                if item.filename == 'Payload/Siskin.app/Info.plist':
                    info = plistlib.loads(data)
                    info['DTSDKName'] = 'iphoneos18.5'
                    data = plistlib.dumps(info)
                destination.writestr(item, data)
        replacement.replace(self.path)
        with self.assertRaisesRegex(ValueError, 'iOS 26'):
            upload.ipa_metadata(self.path)
        self.assertEqual(upload.ipa_metadata(self.path, require_upload_ready=False), ('7.4.0','1'))

    def test_rejects_missing_sdk_manifest(self):
        self.ipa()
        replacement = self.path.with_suffix('.new')
        with zipfile.ZipFile(self.path) as source, zipfile.ZipFile(replacement, 'w') as destination:
            for item in source.infolist():
                if 'OpenSSL.framework' not in item.filename:
                    destination.writestr(item, source.read(item))
        replacement.replace(self.path)
        with self.assertRaisesRegex(ValueError, 'Missing embedded privacy manifest'):
            upload.ipa_metadata(self.path)

    def test_privacy_manifest_without_unused_api_array_is_valid(self):
        check_manifest(plistlib.dumps({'NSPrivacyTracking': False}))

    def test_rejects_tracking_domains_key_even_when_empty(self):
        with self.assertRaisesRegex(ValueError, 'tracking domains entirely'):
            check_manifest(plistlib.dumps({'NSPrivacyTracking': False, 'NSPrivacyTrackingDomains': []}))

    def test_rejects_unused_empty_privacy_arrays(self):
        for key in ['NSPrivacyAccessedAPITypes', 'NSPrivacyCollectedDataTypes']:
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, 'unused empty privacy array'):
                check_manifest(plistlib.dumps({'NSPrivacyTracking': False, key: []}))

    def test_rejects_reason_for_another_api_category(self):
        with self.assertRaisesRegex(ValueError, 'Unexpected reason'):
            check_manifest(plistlib.dumps({'NSPrivacyTracking': False, 'NSPrivacyAccessedAPITypes': [{
                'NSPrivacyAccessedAPIType': 'NSPrivacyAccessedAPICategoryUserDefaults',
                'NSPrivacyAccessedAPITypeReasons': ['35F9.1']}]}))

    def test_rejects_unsigned_sdk_receipt_from_build_3(self):
        with self.assertRaisesRegex(ValueError, 'SDK origin signature'):
            check_sdk_receipt(plistlib.dumps({'signed': False, 'isSecureTimestamp': False,
                'metadata': {'library': 'OpenSSL.framework', 'platform': 'ios'}}), 'OpenSSL')

    def test_accepts_signed_provider_receipt_with_unreported_timestamp(self):
        check_sdk_receipt(plistlib.dumps({'signed': True, 'isSecureTimestamp': False,
            'signatureType':'AppleDeveloperProgram', 'signatureIdentifier':'B7N29972VM',
            'certificates':[b'test certificate'],
            'metadata': {'library': 'OpenSSL.framework', 'platform': 'ios'}}), 'OpenSSL')

    def test_rejects_receipt_from_another_signer(self):
        with self.assertRaisesRegex(ValueError, 'another provider'):
            check_sdk_receipt(plistlib.dumps({'signed': True, 'signatureType':'AppleDeveloperProgram',
                'signatureIdentifier':'OTHERTEAM', 'certificates':[b'other certificate'],
                'metadata': {'library':'OpenSSL.framework','platform':'ios'}}),'OpenSSL')

    def test_rejects_receipt_without_provider_certificate(self):
        with self.assertRaisesRegex(ValueError, 'certificate chain missing'):
            check_sdk_receipt(plistlib.dumps({'signed':True,'signatureType':'AppleDeveloperProgram',
                'signatureIdentifier':'B7N29972VM',
                'metadata':{'library':'OpenSSL.framework','platform':'ios'}}),'OpenSSL')

    def test_receipt_must_match_imported_signing_identity(self):
        with patch.dict('os.environ',{'SIGNING_IDENTITY':'0'*40}), self.assertRaisesRegex(ValueError,'imported distribution identity'):
            check_sdk_receipt(plistlib.dumps({'signed':True,'signatureType':'AppleDeveloperProgram',
                'signatureIdentifier':'B7N29972VM','certificates':[b'test certificate'],
                'metadata':{'library':'OpenSSL.framework','platform':'ios'}}),'OpenSSL')

    def test_late_invalid_binary_is_not_success_after_completed_upload(self):
        api = Mock()
        api.request.return_value = [{'id': 'build-3', 'attributes': {'version': '3', 'processingState': 'INVALID'}}]
        # The real rejected build's upload says COMPLETE and has no build relationship.
        with self.assertRaisesRegex(SystemExit, 'Apple rejected the binary'):
            upload.report_build_processing(api, {'attributes': {'state': {'state': 'COMPLETE'}}}, '6843147928', '3')

    def test_versioned_framework_manifest_keeps_the_root_sealed(self):
        framework = Path(self.temp.name) / 'OpenSSL.framework'
        resources = framework / 'Versions/A/Resources'
        resources.mkdir(parents=True)
        (framework / 'Versions/Current').symlink_to('A', target_is_directory=True)
        (framework / 'Resources').symlink_to('Versions/Current/Resources', target_is_directory=True)
        source = ROOT / 'Privacy/OpenSSL/PrivacyInfo.xcprivacy'
        destination = install_manifest(source, framework)
        self.assertEqual(destination.resolve(), resources / 'PrivacyInfo.xcprivacy')
        self.assertFalse((framework / 'PrivacyInfo.xcprivacy').exists())
        self.assertEqual(destination.read_bytes(), source.read_bytes())

    def test_existing_upstream_manifest_is_not_overwritten(self):
        framework = Path(self.temp.name) / 'OpenSSL.framework'
        framework.mkdir()
        original = framework / 'PrivacyInfo.xcprivacy'
        original.write_bytes(b'upstream manifest')
        with self.assertRaisesRegex(ValueError, 'different manifest'):
            install_manifest(ROOT / 'Privacy/OpenSSL/PrivacyInfo.xcprivacy', framework)
        self.assertEqual(original.read_bytes(), b'upstream manifest')

    def test_rejects_another_application(self):
        self.ipa(main='com.example.unrelated')
        with self.assertRaisesRegex(ValueError, 'registered extensions'):
            upload.ipa_metadata(self.path)

    def test_rejects_mismatched_extension_version(self):
        self.ipa(extension_build='2')
        with self.assertRaisesRegex(ValueError, 'versions differ'):
            upload.ipa_metadata(self.path)

    def operation(self, offset, length, url='https://storage.example/upload'):
        return {'method': 'PUT', 'offset': offset, 'length': length, 'url': url,
                'requestHeaders': [{'name': 'X-Apple-Upload', 'value': 'test'}]}

    def test_sends_exact_parts_without_api_auth_and_without_following_redirects(self):
        self.path.write_bytes(b'abcdefgh')
        received = []
        def handler(request):
            self.assertNotIn('Authorization', request.headers)
            self.assertEqual(request.headers['X-Apple-Upload'], 'test')
            received.append(request.content)
            return httpx.Response(200)
        with httpx.Client(transport=httpx.MockTransport(handler)) as client:
            upload.upload_parts(self.path, [self.operation(3, 5), self.operation(0, 3)], client)
        self.assertEqual(received, [b'abc', b'defgh'])

    def test_rejects_client_containing_api_token(self):
        self.path.write_bytes(b'ab')
        with httpx.Client(headers={'Authorization': 'Bearer test'}) as client:
            with self.assertRaisesRegex(ValueError, 'must not have API authentication'):
                upload.upload_parts(self.path, [self.operation(0, 2)], client)

    def test_rejects_http_or_incomplete_upload_before_any_transfer(self):
        self.path.write_bytes(b'ab')
        def handler(request):
            self.fail('Invalid operation must not send IPA bytes')
        with httpx.Client(transport=httpx.MockTransport(handler)) as client:
            with self.assertRaisesRegex(ValueError, 'HTTPS'):
                upload.upload_parts(self.path, [self.operation(0, 2, 'http://storage.example/upload')], client)
            with self.assertRaisesRegex(ValueError, 'complete IPA'):
                upload.upload_parts(self.path, [self.operation(0, 1)], client)

    def test_rejects_storage_redirect(self):
        self.path.write_bytes(b'ab')
        received = []
        def handler(request):
            received.append(str(request.url))
            return httpx.Response(307, headers={'Location': 'https://other.example/upload'})
        with httpx.Client(transport=httpx.MockTransport(handler), follow_redirects=True) as client:
            with self.assertRaisesRegex(SystemExit, 'HTTP 307'):
                upload.upload_parts(self.path, [self.operation(0, 2)], client)
        self.assertEqual(received, ['https://storage.example/upload'])


if __name__ == '__main__':
    unittest.main()
