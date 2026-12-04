#!/usr/bin/env python3
"""Sign our checksum-verified SDK repackaging, inner slices first, outer bundle last.

The original upstream ZIP checksums remain pinned in update-frameworks.sh. Our
reviewed privacy manifests are installed before signing. SDK authorship/licensing
remains upstream; the signature identifies this fork's distribution of the SDK.
https://developer.apple.com/documentation/xcode/creating-a-multi-platform-binary-framework-bundle
"""
import os
from pathlib import Path
import subprocess

TEAM = 'B7N29972VM'
identity = os.environ.get('SIGNING_IDENTITY')
if not identity:
    raise SystemExit('Install the private distribution identity before signing SDKs')
root = Path(__file__).resolve().parents[1]


def command(*args):
    result = subprocess.run(args, capture_output=True, text=True)
    if result.returncode:
        message = ('SDK signing: ' + result.stderr.strip()).replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')
        print('::error::' + message)
        raise SystemExit(result.returncode)
    return result


def sign(bundle):
    command('codesign', '--force', '--timestamp', '--sign', identity, str(bundle))
    command('codesign', '--verify', '--strict', str(bundle))
    details = command('codesign', '--display', '--verbose=4', str(bundle)).stderr
    if 'TeamIdentifier=' + TEAM not in details or '\nTimestamp=' not in details:
        raise SystemExit('SDK signature lacks our team or secure timestamp: ' + str(bundle))


for name in ['OpenSSL', 'WebRTC']:
    package = root / 'Frameworks' / (name + '.xcframework')
    slices = list(package.rglob(name + '.framework'))
    if not slices:
        raise SystemExit('Expected pinned SDK slices: ' + name)
    for bundle in slices:
        sign(bundle)
    sign(package)
    print('Signed SDK repackaging with our Apple Distribution identity:', name, 'slices:', len(slices))
