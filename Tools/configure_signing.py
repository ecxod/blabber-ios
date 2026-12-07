#!/usr/bin/env python3
"""Install IOS_SIGNING_BUNDLE on an ephemeral macOS runner and prepare archive signing."""
import base64
import datetime as dt
import gzip
import fnmatch
import io
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import subprocess

TEAM = 'B7N29972VM'
GROUP = 'group.de.xmpp.blabber.shared'
TARGETS = {
    'de.xmpp.blabber': 'FE94E54D1CCBA74F00FAE755',
    'de.xmpp.blabber.Share': 'FE4DDF601F39E0B600A4CE5A',
    'de.xmpp.blabber.NotificationService': 'FE759FAA2370ACA4001E78D9',
}


def run(*args):
    result = subprocess.run(args, capture_output=True)
    if result.returncode:
        # Never echo command arguments: security import contains passwords.
        raise SystemExit(f'{args[0]} {args[1]} failed: ' + result.stderr.decode(errors='replace'))
    return result.stdout


def main():
    os.umask(0o077)
    encoded = os.environ.get('IOS_SIGNING_BUNDLE', '')
    if not encoded:
        raise SystemExit('Create the repository Actions secret IOS_SIGNING_BUNDLE first')
    compressed = base64.b64decode(encoded.strip(), validate=True)
    with gzip.GzipFile(fileobj=io.BytesIO(compressed)) as stream:
        raw = stream.read(512 * 1024 + 1)
    if len(raw) > 512 * 1024:
        raise SystemExit('Signing bundle exceeds size limit')
    bundle = json.loads(raw)
    if bundle['version'] != 1 or bundle['team'] != TEAM or set(bundle['profiles']) != set(TARGETS):
        raise SystemExit('Unexpected signing bundle version, team or app identifiers')
    work = Path(os.environ['RUNNER_TEMP']) / 'siskin-signing'
    work.mkdir(mode=0o700, exist_ok=True)
    keychain = work / 'signing.keychain-db'
    password = secrets.token_urlsafe(32)
    run('security', 'create-keychain', '-p', password, str(keychain))
    run('security', 'set-keychain-settings', '-lut', '3600', str(keychain))
    run('security', 'unlock-keychain', '-p', password, str(keychain))
    run('security', 'list-keychains', '-d', 'user', '-s', str(keychain), 'login.keychain-db')
    p12 = work / 'distribution.p12'
    p12.write_bytes(base64.b64decode(bundle['p12'], validate=True))
    run('security', 'import', str(p12), '-P', bundle['password'], '-k', str(keychain),
        '-T', '/usr/bin/codesign', '-T', '/usr/bin/security')
    run('security', 'set-key-partition-list', '-S', 'apple-tool:,apple:,codesign:', '-s',
        '-k', password, str(keychain))
    p12.unlink()
    identities = run('security', 'find-identity', '-v', '-p', 'codesigning', str(keychain)).decode()
    matches = re.findall(r'\b([A-F0-9]{40}) "Apple Distribution:[^\n]+\(' + TEAM + r'\)"', identities)
    if len(matches) != 1:
        raise SystemExit('Expected exactly one valid Apple Distribution signing identity for our team')
    identity = matches[0]
    profile_dir = Path.home() / 'Library/MobileDevice/Provisioning Profiles'
    profile_dir.mkdir(parents=True, exist_ok=True)
    profiles = {}
    for identifier, encoded_profile in bundle['profiles'].items():
        temp = work / (identifier + '.mobileprovision')
        temp.write_bytes(base64.b64decode(encoded_profile, validate=True))
        info = plistlib.loads(run('security', 'cms', '-D', '-i', str(temp)))
        ent = info['Entitlements']
        if info['TeamIdentifier'] != [TEAM] or ent['application-identifier'] != TEAM + '.' + identifier:
            raise SystemExit('Profile identity mismatch: ' + identifier)
        if GROUP not in ent.get('com.apple.security.application-groups', []):
            raise SystemExit('Shared App Group missing: ' + identifier)
        if identifier == 'de.xmpp.blabber' and not any(fnmatch.fnmatchcase(TEAM + '.de.xmpp.blabber.openpgp', pattern)
                for pattern in ent.get('keychain-access-groups', [])):
            raise SystemExit('Main profile missing isolated OpenPGP Keychain group')
        if (info['ExpirationDate'] <= dt.datetime.now(dt.timezone.utc).replace(tzinfo=None)
                or info.get('ProvisionedDevices') or ent.get('get-task-allow')):
            raise SystemExit('Expired profile or unexpected distribution type: ' + identifier)
        if identifier == 'de.xmpp.blabber' and (ent.get('aps-environment') != 'production'
                or not ent.get('com.apple.developer.usernotifications.communication')):
            raise SystemExit('Main profile missing production push or Communication Notifications')
        (profile_dir / (info['UUID'] + '.mobileprovision')).write_bytes(temp.read_bytes())
        profiles[identifier] = info['UUID']
        print('Installed distribution profile for', identifier)
    # Modify only runner checkout settings. Individual profiles must not be passed
    # globally: extensions require their own profile and frameworks need none.
    project = Path('SiskinIM.xcodeproj/project.pbxproj')
    text = project.read_text()
    for identifier, config_id in TARGETS.items():
        pattern = r'(' + config_id + r' /\* Release \*/ = \{\n\s*isa = XCBuildConfiguration;\n\s*buildSettings = \{)(.*?)(\n\s*\};\n\s*name = Release;\n\s*\};)'
        def patch(match):
            settings = re.sub(r'^\s*PROVISIONING_PROFILE(?:_SPECIFIER)? = .*?;\n', '\n', match[2], flags=re.M)
            if identifier == 'de.xmpp.blabber':
                entitlements = plistlib.loads(Path('SiskinIM.entitlements').read_bytes())
                entitlements['aps-environment'] = 'production'
                path = work / 'distribution.entitlements'
                path.write_bytes(plistlib.dumps(entitlements))
                settings = re.sub(r'CODE_SIGN_ENTITLEMENTS = .*?;',
                                  'CODE_SIGN_ENTITLEMENTS = "' + str(path) + '";', settings)
            settings += '\n\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "' + profiles[identifier] + '";'
            return match[1] + settings + match[3]
        text, count = re.subn(pattern, patch, text, count=1, flags=re.S)
        if count != 1:
            raise SystemExit('Release configuration not found: ' + identifier)
    project.write_text(text)
    export = {'method': 'app-store-connect', 'destination': 'export',
              'teamID': TEAM, 'signingStyle': 'manual', 'signingCertificate': identity,
              'provisioningProfiles': profiles, 'manageAppVersionAndBuildNumber': False,
              'uploadSymbols': True}
    (work / 'ExportOptions.plist').write_bytes(plistlib.dumps(export))
    with open(os.environ['GITHUB_ENV'], 'a') as env:
        env.write('SIGNING_IDENTITY=' + identity + '\n')


if __name__ == '__main__':
    main()
