"""Check exported iPhone bundle identities, SDK and embedded privacy manifests."""
import argparse
from pathlib import Path
import plistlib
import re
import zipfile

BUNDLE = 'de.xmpp.siskin'
IDENTIFIERS = {BUNDLE, BUNDLE + '.Share', BUNDLE + '.NotificationService'}


def check_sdk(info):
    sdk = re.fullmatch(r'iphoneos(\d+)(?:\.\d+)*', info.get('DTSDKName', ''))
    if not sdk or int(sdk[1]) < 26:
        raise ValueError('Apple uploads require an iOS 26 or newer SDK; select Xcode 26 explicitly')


def check_manifest(data):
    info = plistlib.loads(data)
    if info.get('NSPrivacyTracking') is not False:
        raise ValueError('Unexpected tracking declaration')
    if not isinstance(info.get('NSPrivacyAccessedAPITypes'), list):
        raise ValueError('Missing required-reason API declaration')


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
            raise ValueError('IPA must contain de.xmpp.siskin and its two registered extensions')
        if len(set(apps.values())) != 1:
            raise ValueError('Main application and extension versions differ')
        main = plistlib.loads(archive.read(mains[0]))
        if main['CFBundleIdentifier'] != BUNDLE:
            raise ValueError('Unexpected main application identifier')
        if require_upload_ready:
            check_sdk(main)
            required = [name.removesuffix('Info.plist') + 'PrivacyInfo.xcprivacy' for name in infos]
            required += [root + 'Frameworks/' + name + '.framework/PrivacyInfo.xcprivacy'
                         for name in ['OpenSSL', 'WebRTC', 'Shared']]
            for name in required:
                if name not in archive.namelist():
                    raise ValueError('Missing embedded privacy manifest: ' + name)
                check_manifest(archive.read(name))
        return apps[BUNDLE]


def validate_archive(app):
    main = plistlib.loads((app / 'Info.plist').read_bytes())
    check_sdk(main)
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
    parser.add_argument('--app', required=True, type=Path)
    validate_archive(parser.parse_args().app)
