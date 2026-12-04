"""Recover an existing iPhone artifact for diagnosis without another Mac build."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import zipfile

from Tools.apple_build_validation import ipa_metadata

match = re.fullmatch(r'source-release-recover-(\d+)', os.environ['GITHUB_REF_NAME'])
if not match:
    raise SystemExit('Recovery tag must identify the existing Actions run')
run_id = match[1]
repository = os.environ['GITHUB_REPOSITORY']
run = json.loads(subprocess.check_output(['gh', 'api', f'repos/{repository}/actions/runs/{run_id}']))
if run['path'].split('@')[0] != '.github/workflows/ios-signed.yml':
    raise SystemExit('Recovery requires this repository\'s iPhone workflow')
output = Path(os.environ['RUNNER_TEMP']) / 'recovered'
output.mkdir(parents=True, exist_ok=True)
subprocess.run(['gh', 'run', 'download', run_id, '--repo', repository,
                '--name', 'Siskin-iPhone-' + str(run['run_number']), '--dir', str(output / 'artifact')], check=True)
files = list((output / 'artifact').rglob('*.ipa'))
if len(files) != 1:
    raise SystemExit('Expected one previously exported IPA')
version, build = ipa_metadata(files[0], require_upload_ready=False)
if build != str(run['run_number']):
    raise SystemExit('Artifact build number does not match the source run')
ipa = output / 'Siskin.ipa'
shutil.move(files[0], ipa)
with ipa.open('rb') as stream:
    checksum = hashlib.file_digest(stream, 'sha256').hexdigest()
report = {'sourceRun': int(run_id), 'sourceCommit': run['head_sha'], 'version': version,
          'build': build, 'sha256': checksum, 'sdkReceipts': {}}
with zipfile.ZipFile(ipa) as archive:
    for sdk in ['OpenSSL', 'WebRTC']:
        name = 'Signatures/' + sdk + '.xcframework-ios.signature'
        data = archive.read(name)
        info = plistlib.loads(data)
        report['sdkReceipts'][sdk] = {k: info.get(k) for k in
            ['signed', 'isSecureTimestamp', 'timestamp', 'signatureType', 'signatureIdentifier', 'metadata']}
        report['sdkReceipts'][sdk]['certificateCount'] = len(info.get('certificates') or [])
(output / 'sdk-signature-report.json').write_text(json.dumps(report, indent=2))
(output / 'SHA256SUMS').write_text(checksum + '  Siskin.ipa\n')
(output / 'release-notes.txt').write_text(
    f'Recovered iPhone build {version} ({build}) from existing Actions run {run_id}.\n\n'
    f'Original app source commit: {run["head_sha"]}\n'
    'No app compilation or signing was repeated. This recovery provides the existing\n'
    'IPA and SDK receipt diagnostics for inspection before Apple submission.\n')
print('Recovered existing IPA:', version, build)
print(json.dumps(report, indent=2))
