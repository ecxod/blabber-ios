"""Fail before building if Blabber's app, extensions or gateway regain another identity."""
import json
from pathlib import Path
import plistlib
import re

BUNDLE = 'de.xmpp.blabber'
GROUP = 'group.de.xmpp.blabber.shared'
ENTITLEMENTS = ['SiskinIM.entitlements', 'SiskinIM - Share/SiskinIM - Share.entitlements',
                'NotificationService/NotificationService.entitlements']


def check_identity(root):
    root = Path(root)
    project = (root / 'SiskinIM.xcodeproj/project.pbxproj').read_text()
    identifiers = {value.strip().strip('"') for value in
                   re.findall(r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([^;]+);', project)}
    expected = {BUNDLE, BUNDLE + '.Share', BUNDLE + '.NotificationService', BUNDLE + '.Shared'}
    if identifiers != expected:
        raise ValueError('Xcode targets must use only de.xmpp.blabber and its registered extensions/framework')
    for name in ENTITLEMENTS:
        entitlements = plistlib.loads((root / name).read_bytes())
        if entitlements.get('com.apple.security.application-groups') != [GROUP]:
            raise ValueError('Unexpected Blabber App Group: ' + name)
        keychains = entitlements.get('keychain-access-groups', [])
        allowed = {'$(AppIdentifierPrefix)' + BUNDLE, '$(AppIdentifierPrefix)' + BUNDLE + '.openpgp'}
        if any(group not in allowed for group in keychains):
            raise ValueError('Unexpected Blabber keychain group: ' + name)
        if name != ENTITLEMENTS[-1] and '$(AppIdentifierPrefix)' + BUNDLE not in keychains:
            raise ValueError('Missing shared Blabber keychain group: ' + name)
    policy = (root / 'Shared/DeploymentPolicy.swift').read_text()
    services = re.findall(r'\bpushService\s*=\s*"([^"]+)"', policy)
    if services != ['push-blabber.xmpp.de']:
        raise ValueError('Blabber must use its dedicated push component')
    config = json.loads((root / 'Backend/deploy/config.blabber.example.json').read_text())
    if (config.get('component_jid'), config.get('topic'), config.get('environment')) != (
            'push-blabber.xmpp.de', BUNDLE, 'production'):
        raise ValueError('Blabber gateway component, APNs topic and environment must match')


if __name__ == '__main__':
    check_identity(Path(__file__).resolve().parents[1])
    print('Blabber identity: Xcode targets, App Groups, keychain groups and push deployment PASS')
