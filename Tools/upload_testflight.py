#!/usr/bin/env python3
"""Upload this fork's signed IPA using Apple's Build Uploads API from Linux/macOS.

Uses the local App Store Connect key; never stores it in GitHub or upload state.
Creates a TestFlight build upload, without submitting an App Store release.
API: https://developer.apple.com/documentation/appstoreconnectapi/build-uploads
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import time
from urllib.parse import urlsplit
import zipfile

import httpx
import jwt

BUNDLE = 'de.xmpp.siskin'
IDENTIFIERS = {BUNDLE, BUNDLE + '.Share', BUNDLE + '.NotificationService'}


def ipa_metadata(path):
    """Require the expected main app and both extensions, with matching versions."""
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
        if set(apps) != IDENTIFIERS or BUNDLE not in apps:
            raise ValueError('IPA must contain de.xmpp.siskin and its two registered extensions')
        if len(set(apps.values())) != 1:
            raise ValueError('Main application and extension versions differ')
        if plistlib.loads(archive.read(mains[0]))['CFBundleIdentifier'] != BUNDLE:
            raise ValueError('Unexpected main application identifier')
        return apps[BUNDLE]


def upload_parts(path, operations, client):
    """Send only file bytes and Apple's storage headers; never forward API auth."""
    if client.headers.get('Authorization') or client.auth is not None:
        raise ValueError('Storage client must not have API authentication')
    operations = sorted(operations, key=lambda x: x['offset'])
    expected = 0
    for op in operations:
        parsed = urlsplit(op['url'])
        if parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password:
            raise ValueError('Apple storage upload requires an HTTPS URL without user info')
        if op['method'].upper() != 'PUT' or op['offset'] != expected or op['length'] <= 0:
            raise ValueError('Invalid or noncontiguous upload operations')
        expected += op['length']
    if expected != path.stat().st_size:
        raise ValueError('Upload operations do not cover the complete IPA')
    with path.open('rb') as source:
        for index, op in enumerate(operations, 1):
            source.seek(op['offset'])
            content = source.read(op['length'])
            if len(content) != op['length']:
                raise ValueError('IPA changed during upload')
            headers = {h['name']: h['value'] for h in op.get('requestHeaders', [])}
            for attempt in range(3):
                try:
                    response = client.put(op['url'], content=content, headers=headers, follow_redirects=False)
                except httpx.TransportError:
                    if attempt == 2:
                        raise SystemExit('Apple storage transfer failed; retry the same command') from None
                else:
                    if response.is_success:
                        break
                    if response.status_code not in (408, 429, 500, 502, 503, 504):
                        raise SystemExit(f'Apple storage returned HTTP {response.status_code}')
                    if attempt == 2:
                        raise SystemExit(f'Apple storage still returned HTTP {response.status_code}')
                time.sleep(2 ** attempt)
            print(f'Uploaded IPA part {index}/{len(operations)}', flush=True)


class AppleAPI:
    def __init__(self, key, key_id, issuer):
        self.key, self.key_id, self.issuer = key, key_id, issuer
        self.client = httpx.Client(base_url='https://api.appstoreconnect.apple.com',
                                   trust_env=False, timeout=30, follow_redirects=False)

    def request(self, method, path, **kwargs):
        now = int(time.time())
        token = jwt.encode({'iss': self.issuer, 'aud': 'appstoreconnect-v1',
                            'iat': now, 'exp': now + 600}, self.key, algorithm='ES256',
                           headers={'kid': self.key_id})
        response = self.client.request(method, path, headers={'Authorization': 'Bearer ' + token}, **kwargs)
        if not response.is_success:
            errors = response.json().get('errors', [])
            raise SystemExit(f'Apple {method} {path}: HTTP {response.status_code}: ' +
                             '; '.join(x.get('detail', x.get('title', '')) for x in errors))
        return response.json()['data']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ipa', required=True, type=Path)
    parser.add_argument('--app-id', required=True)
    parser.add_argument('--key', required=True, type=Path)
    parser.add_argument('--key-id', required=True)
    parser.add_argument('--issuer', required=True)
    parser.add_argument('--state-dir', required=True, type=Path)
    parser.add_argument('--status', action='store_true', help='Read status without uploading or modifying Apple data')
    args = parser.parse_args()
    os.umask(0o077)
    root = Path(__file__).resolve().parents[1]
    state_dir = args.state_dir.resolve()
    if state_dir == root or root in state_dir.parents:
        parser.error('Upload state must live outside the repository')
    version, build = ipa_metadata(args.ipa)
    with args.ipa.open('rb') as f:
        digest = hashlib.file_digest(f, 'sha256').hexdigest()
    state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    state_dir.chmod(0o700)
    state_path = state_dir / (digest + '.json')
    state = json.loads(state_path.read_text()) if state_path.exists() else {}
    if state and (state['sha256'] != digest or state['app_id'] != args.app_id):
        raise SystemExit('Upload state belongs to another IPA or application')

    def persist():
        temporary = state_path.with_suffix('.tmp')
        temporary.write_text(json.dumps(state, indent=2))
        temporary.chmod(0o600)
        temporary.replace(state_path)

    api = AppleAPI(args.key.read_bytes(), args.key_id, args.issuer)
    app = api.request('GET', '/v1/apps/' + args.app_id)
    if app['attributes']['bundleId'] != BUNDLE:
        raise SystemExit('Apple app record does not match de.xmpp.siskin')
    print(f'App {args.app_id}: {BUNDLE}, version {version}, build {build}', flush=True)
    if args.status:
        if not state.get('upload_id'):
            raise SystemExit('This IPA has no locally recorded upload yet')
    else:
        if not state.get('upload_id'):
            existing = api.request('GET', '/v1/builds', params={'filter[app]': args.app_id,
                                   'filter[version]': build, 'limit': '200'})
            if existing:
                raise SystemExit('That build number already exists at Apple; inspect it before uploading')
            upload = api.request('POST', '/v1/buildUploads', json={'data': {
                'type': 'buildUploads', 'attributes': {'platform': 'IOS',
                    'cfBundleShortVersionString': version, 'cfBundleVersion': build},
                'relationships': {'app': {'data': {'type': 'apps', 'id': args.app_id}}}}})
            state.update(sha256=digest, app_id=args.app_id, version=version, build=build,
                         upload_id=upload['id'])
            persist()
        if not state.get('file_id'):
            reservation = api.request('POST', '/v1/buildUploadFiles', json={'data': {
                'type': 'buildUploadFiles', 'attributes': {'assetType': 'ASSET', 'uti': 'com.apple.ipa',
                    'fileName': args.ipa.name, 'fileSize': args.ipa.stat().st_size},
                'relationships': {'buildUpload': {'data': {'type': 'buildUploads', 'id': state['upload_id']}}}}})
            state['file_id'] = reservation['id']
            persist()
        file = api.request('GET', '/v1/buildUploadFiles/' + state['file_id'])
        delivery = file['attributes']['assetDeliveryState']['state']
        if delivery == 'AWAITING_UPLOAD':
            with httpx.Client(trust_env=False, timeout=180, follow_redirects=False) as storage:
                upload_parts(args.ipa, file['attributes']['uploadOperations'], storage)
            with args.ipa.open('rb') as f:
                checksum = hashlib.file_digest(f, 'md5').hexdigest()
            api.request('PATCH', '/v1/buildUploadFiles/' + state['file_id'], json={'data': {
                'type': 'buildUploadFiles', 'id': state['file_id'], 'attributes': {'uploaded': True,
                    'sourceFileChecksums': {'file': {'algorithm': 'MD5', 'hash': checksum}}}}})
        elif delivery == 'FAILED':
            raise SystemExit('Apple file delivery failed: ' + json.dumps(file['attributes']['assetDeliveryState']))
    upload = api.request('GET', '/v1/buildUploads/' + state['upload_id'], params={'include': 'build'})
    print('Upload ID:', state['upload_id'])
    print('Upload state:', json.dumps(upload['attributes']['state']))
    relation = upload.get('relationships', {}).get('build', {}).get('data')
    if relation:
        build_info = api.request('GET', '/v1/builds/' + relation['id'])
        print('Build processing:', json.dumps({k: build_info['attributes'].get(k) for k in
              ['version', 'processingState', 'usesNonExemptEncryption', 'uploadedDate']}))
    if upload['attributes']['state']['state'] == 'FAILED':
        raise SystemExit(1)


if __name__ == '__main__':
    main()
