#!/usr/bin/env python3
"""Create this fork's distribution identity and profiles; never revoke credentials.

Requires httpx, PyJWT and cryptography. All output files must live outside Git.
The resulting compressed bundle contains signing material, but no ASC API key.
"""
import argparse
import base64
import datetime as dt
import gzip
import json
import os
from pathlib import Path
import plistlib
import secrets
import subprocess
import time

import httpx
import jwt
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

TEAM = 'B7N29972VM'
GROUP = 'group.de.xmpp.blabber.shared'
BUNDLES = ('de.xmpp.blabber', 'de.xmpp.blabber.Share', 'de.xmpp.blabber.NotificationService')


def save(path, data):
    with open(path, 'wb') as f:
        os.chmod(path, 0o600)
        f.write(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--key', required=True, type=Path)
    parser.add_argument('--key-id', required=True)
    parser.add_argument('--issuer', required=True)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--certificate-only', action='store_true')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    output = args.output.resolve()
    if output == root or root in output.parents:
        parser.error('Signing credentials must be stored outside the repository')
    os.umask(0o077)
    output.mkdir(parents=True, exist_ok=True)
    output.chmod(0o700)
    state_path = output / 'state.json'
    state = json.loads(state_path.read_text()) if state_path.exists() else {}

    def persist():
        save(state_path, json.dumps(state, indent=2).encode())

    now = int(time.time())
    token = jwt.encode({'iss': args.issuer, 'aud': 'appstoreconnect-v1',
                        'iat': now, 'exp': now + 600}, args.key.read_bytes(),
                       algorithm='ES256', headers={'kid': args.key_id})
    with httpx.Client(base_url='https://api.appstoreconnect.apple.com', timeout=30,
                      trust_env=False, headers={'Authorization': 'Bearer ' + token}) as api:
        def request(method, path, **kwargs):
            response = api.request(method, path, **kwargs)
            if not response.is_success:
                errors = response.json().get('errors', [])
                raise SystemExit(f'Apple {method} {path}: HTTP {response.status_code}: ' +
                                 '; '.join(x.get('detail', x.get('title', '')) for x in errors))
            return response.json()['data']

        private_path = output / 'distribution.key'
        if 'certificate_id' not in state:
            if not private_path.exists():
                private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
                save(private_path, private.private_bytes(serialization.Encoding.PEM,
                     serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
            private = serialization.load_pem_private_key(private_path.read_bytes(), password=None)
            csr = x509.CertificateSigningRequestBuilder().subject_name(x509.Name([
                x509.NameAttribute(NameOID.COMMON_NAME, 'XMPPde Siskin GitHub Builds'),
                x509.NameAttribute(NameOID.ORGANIZATIONAL_UNIT_NAME, TEAM),
            ])).sign(private, hashes.SHA256()).public_bytes(serialization.Encoding.PEM)
            cert = request('POST', '/v1/certificates', json={'data': {
                'type': 'certificates', 'attributes': {'certificateType': 'DISTRIBUTION',
                                                    'csrContent': csr.decode()}}})
            state['certificate_id'] = cert['id']
            persist()
        cert = request('GET', '/v1/certificates/' + state['certificate_id'])
        der = base64.b64decode(cert['attributes']['certificateContent'], validate=True)
        certificate = x509.load_der_x509_certificate(der)
        private = serialization.load_pem_private_key(private_path.read_bytes(), password=None)
        if certificate.public_key().public_numbers() != private.public_key().public_numbers():
            raise SystemExit('Certificate and local private key do not match')
        if certificate.subject.get_attributes_for_oid(NameOID.ORGANIZATIONAL_UNIT_NAME)[0].value != TEAM:
            raise SystemExit('Certificate belongs to a different Apple team')
        if certificate.not_valid_after_utc <= dt.datetime.now(dt.timezone.utc):
            raise SystemExit('Distribution certificate expired; review before replacing it')
        save(output / 'distribution.cer', der)
        if 'p12_password' not in state:
            state['p12_password'] = secrets.token_urlsafe(32)
            persist()
        p12 = pkcs12.serialize_key_and_certificates(b'XMPPde Siskin Builds', private,
            certificate, None, serialization.PrivateFormat.PKCS12.encryption_builder()
            .kdf_rounds(20000).key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC)
            .hmac_hash(hashes.SHA1()).build(state['p12_password'].encode()))
        save(output / 'distribution.p12', p12)
        print('Distribution identity ready:', state['certificate_id'],
              'expires', certificate.not_valid_after_utc.date())
        if args.certificate_only:
            return

        profiles = {}
        for bundle in BUNDLES:
            matches = request('GET', '/v1/bundleIds', params={'filter[identifier]': bundle})
            exact = [x for x in matches if x['attributes']['identifier'] == bundle]
            if len(exact) != 1:
                raise SystemExit(f'Expected exactly one registered identifier for {bundle}')
            bundle_id = exact[0]['id']
            if bundle == BUNDLES[0]:
                capabilities = request('GET', f'/v1/bundleIds/{bundle_id}/bundleIdCapabilities')
                if 'USERNOTIFICATIONS_COMMUNICATION' not in {x['attributes']['capabilityType'] for x in capabilities}:
                    raise SystemExit('Enable Communication Notifications on de.xmpp.blabber in the Apple Developer portal first')
            profile_id = state.setdefault('profile_ids', {}).get(bundle)
            if profile_id:
                profile = request('GET', '/v1/profiles/' + profile_id)
                if profile['attributes']['profileState'] != 'ACTIVE':
                    raise SystemExit(f'Profile {bundle} invalid; review before replacing it')
            else:
                profile = request('POST', '/v1/profiles', json={'data': {
                    'type': 'profiles',
                    'attributes': {'name': 'XMPPde Siskin ' + bundle + ' ' + state['certificate_id'],
                                   'profileType': 'IOS_APP_STORE'},
                    'relationships': {
                        'bundleId': {'data': {'type': 'bundleIds', 'id': bundle_id}},
                        'certificates': {'data': [{'type': 'certificates', 'id': state['certificate_id']}]},
                    }}})
                state['profile_ids'][bundle] = profile['id']
                persist()
            raw = base64.b64decode(profile['attributes']['profileContent'], validate=True)
            decoded = subprocess.run(['openssl', 'cms', '-verify', '-inform', 'DER', '-noverify'],
                                     input=raw, capture_output=True, check=True).stdout
            info = plistlib.loads(decoded)
            ent = info['Entitlements']
            if info['TeamIdentifier'] != [TEAM] or ent['application-identifier'] != TEAM + '.' + bundle:
                raise SystemExit('Profile identity mismatch for ' + bundle)
            if GROUP not in ent.get('com.apple.security.application-groups', []):
                raise SystemExit('App Group not linked for ' + bundle)
            if info.get('ProvisionedDevices') or ent.get('get-task-allow'):
                raise SystemExit('Expected an App Store distribution profile')
            if der not in info['DeveloperCertificates']:
                raise SystemExit('Profile does not include our certificate')
            if bundle == BUNDLES[0] and (ent.get('aps-environment') != 'production' or
                    not ent.get('com.apple.developer.usernotifications.communication')):
                raise SystemExit('Main profile missing production push or communication notifications')
            save(output / (bundle + '.mobileprovision'), raw)
            profiles[bundle] = base64.b64encode(raw).decode()
            print('Profile ready:', bundle, info['UUID'], 'expires', info['ExpirationDate'].date())
        bundle = {'version': 1, 'team': TEAM, 'p12': base64.b64encode(p12).decode(),
                  'password': state['p12_password'], 'profiles': profiles}
        encoded = base64.b64encode(gzip.compress(json.dumps(bundle).encode(), mtime=0))
        if len(encoded) > 48 * 1024:
            raise SystemExit('Compressed signing bundle exceeds GitHub secret size limit')
        save(output / 'IOS_SIGNING_BUNDLE.txt', encoded + b'\n')
        print('GitHub secret bundle written outside Git:', output / 'IOS_SIGNING_BUNDLE.txt',
              '(' + str(len(encoded)) + ' bytes)')


if __name__ == '__main__':
    main()
