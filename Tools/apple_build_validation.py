"""Check exported iPhone bundle identities, SDK and embedded privacy manifests."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import zipfile

TEAM = 'B7N29972VM'
BUNDLE = 'de.xmpp.blabber'
IDENTIFIERS = {BUNDLE, BUNDLE + '.Share', BUNDLE + '.NotificationService'}


def check_sdk(info):
    sdk = re.fullmatch(r'iphoneos(\d+)(?:\.\d+)*', info.get('DTSDKName', ''))
    if not sdk or int(sdk[1]) < 26:
        raise ValueError('Apple uploads require an iOS 26 or newer SDK; select Xcode 26 explicitly')


# Current required-reason API uses in this fork. See Apple's NSPrivacyAccessedAPIType.
APPROVED_REASONS = {
    'NSPrivacyAccessedAPICategoryUserDefaults': {'CA92.1', '1C8F.1'},
    'NSPrivacyAccessedAPICategoryFileTimestamp': {'C617.1', '3B52.1'},
    'NSPrivacyAccessedAPICategoryDiskSpace': {'85F4.1'},
    'NSPrivacyAccessedAPICategorySystemBootTime': {'35F9.1'},
}


def check_manifest(data):
    info = plistlib.loads(data)
    if not isinstance(info, dict) or info.get('NSPrivacyTracking') is not False:
        raise ValueError('Unexpected tracking declaration')
    # Apple DTS documents rejection even for an empty domains key with tracking=false.
    if 'NSPrivacyTrackingDomains' in info:
        raise ValueError('Remove tracking domains entirely when tracking is disabled')
    for key in ['NSPrivacyAccessedAPITypes', 'NSPrivacyCollectedDataTypes']:
        if key in info and (not isinstance(info[key], list) or not info[key]):
            raise ValueError('Remove unused empty privacy array: ' + key)
    for entry in info.get('NSPrivacyAccessedAPITypes', []):
        category = entry.get('NSPrivacyAccessedAPIType')
        reasons = entry.get('NSPrivacyAccessedAPITypeReasons')
        if category not in APPROVED_REASONS or not isinstance(reasons, list) or not reasons:
            raise ValueError('Invalid required-reason API declaration')
        if any(reason not in APPROVED_REASONS[category] for reason in reasons):
            raise ValueError('Unexpected reason for API category: ' + category)


def check_sdk_receipt(data, sdk):
    receipt = plistlib.loads(data)
    if receipt.get('signed') is not True:
        raise ValueError('SDK origin signature missing: ' + sdk)
    if receipt.get('signatureType') != 'AppleDeveloperProgram' or receipt.get('signatureIdentifier') != TEAM:
        raise ValueError('SDK origin signature belongs to another provider: ' + sdk)
    certificates = receipt.get('certificates')
    if not isinstance(certificates, list) or not certificates or any(not isinstance(cert, bytes) or not cert for cert in certificates):
        raise ValueError('SDK origin signature certificate chain missing: ' + sdk)
    expected_identity = os.environ.get('SIGNING_IDENTITY')
    if expected_identity and hashlib.sha1(certificates[0]).hexdigest().upper() != expected_identity.upper():
        raise ValueError('SDK signer differs from the imported distribution identity: ' + sdk)
    # Xcode can emit signed=true with a valid provider/certificate chain but
    # isSecureTimestamp=false. Verify the timestamp directly on each SDK package
    # before compilation (sign_sdk_packages.py); treat this receipt flag as diagnostic.
    metadata = receipt.get('metadata', {})
    if metadata.get('library') != sdk + '.framework' or metadata.get('platform') != 'ios':
        raise ValueError('SDK origin receipt describes another library/platform: ' + sdk)


def check_release_telemetry(version, names):
    """The public 7.5+ release must not accidentally regain the telemetry SDK."""
    numbers = tuple(int(part) for part in version.split('.'))
    if numbers >= (7, 5):
        if any('sentry' in name.lower() for name in names):
            raise ValueError('Sentry must not be embedded in the public release')


def ipa_metadata(path, require_upload_ready=True):
    with zipfile.ZipFile(path) as archive:
        mains = [p for p in archive.namelist() if p.startswith('Payload/') and
                 p.endswith('.app/Info.plist') and len(p.split('/')) == 3]
        if len(mains) != 1:
            raise ValueError('Expected exactly one main iPhone application')
        root = mains[0].removesuffix('Info.plist')
        infos = [mains[0]] + [p for p in archive.namelist() if p.startswith(root + 'PlugIns/')
                 and p.endswith('.appex/Info.plist') and len(p.split('/')) == 5]
        apps = {}
        for name in infos:
            if archive.getinfo(name).file_size > 1024 * 1024:
                raise ValueError('Unexpectedly large application Info.plist')
            info = plistlib.loads(archive.read(name))
            identifier = info['CFBundleIdentifier']
            if identifier in apps:
                raise ValueError('Duplicate application identifier')
            apps[identifier] = (str(info['CFBundleShortVersionString']), str(info['CFBundleVersion']))
        if set(apps) != IDENTIFIERS:
            raise ValueError('IPA must contain de.xmpp.blabber and its two registered extensions')
        if len(set(apps.values())) != 1:
            raise ValueError('Main application and extension versions differ')
        main = plistlib.loads(archive.read(mains[0]))
        if main['CFBundleIdentifier'] != BUNDLE:
            raise ValueError('Unexpected main application identifier')
        if require_upload_ready:
            check_release_telemetry(main['CFBundleShortVersionString'], archive.namelist())
            check_sdk(main)
            required = [name.removesuffix('Info.plist') + 'PrivacyInfo.xcprivacy' for name in infos]
            required += [root + 'Frameworks/' + name + '.framework/PrivacyInfo.xcprivacy'
                         for name in ['OpenSSL', 'WebRTC', 'Shared']]
            for name in required:
                if name not in archive.namelist():
                    raise ValueError('Missing embedded privacy manifest: ' + name)
                check_manifest(archive.read(name))
            for sdk in ['OpenSSL', 'WebRTC']:
                name = 'Signatures/' + sdk + '.xcframework-ios.signature'
                if name not in archive.namelist():
                    raise ValueError('Missing SDK origin signature receipt: ' + sdk)
                check_sdk_receipt(archive.read(name), sdk)
        return apps[BUNDLE]


def validate_archive(app):
    main = plistlib.loads((app / 'Info.plist').read_bytes())
    check_sdk(main)
    check_release_telemetry(main['CFBundleShortVersionString'], (str(p.relative_to(app)) for p in app.rglob('*')))
    apps = [app] + list((app / 'PlugIns').glob('*.appex'))
    identifiers = set()
    versions = set()
    for bundle in apps:
        info = plistlib.loads((bundle / 'Info.plist').read_bytes())
        identifiers.add(info['CFBundleIdentifier'])
        versions.add((info['CFBundleShortVersionString'], info['CFBundleVersion']))
    if identifiers != IDENTIFIERS or len(apps) != 3 or len(versions) != 1:
        raise ValueError('Archive app/extension identity or version mismatch')
    for bundle in apps + [app / 'Frameworks' / (name + '.framework') for name in ['OpenSSL','WebRTC','Shared']]:
        check_manifest((bundle / 'PrivacyInfo.xcprivacy').read_bytes())
    print('Archive validated:', main['DTSDKName'], 'three app bundles, six privacy manifests')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument('--app', type=Path)
    target.add_argument('--ipa', type=Path)
    args = parser.parse_args()
    if args.app:
        validate_archive(args.app)
    else:
        print('IPA SDK, privacy and origin-signature preflight passed:', ipa_metadata(args.ipa))
