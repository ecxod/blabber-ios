"""Check the pinned Martin XML implementation with unchanged production sources."""
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
martin = Path(os.environ.get('BLABBER_MARTIN_SOURCE', str(Path.home() / 'Library/Caches/M1Dev/BlabberSourcePackages/checkouts/Martin')))
out = Path(os.environ.get('RUNNER_TEMP', '/tmp')) / 'blabber-message-utf8-checks'
out.mkdir(parents=True, exist_ok=True)
sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
sources = sorted((martin / 'Sources/Martin/xml').glob('*.swift'))
if len(sources) != 7:
    raise SystemExit('Provide the existing pinned Martin checkout through BLABBER_MARTIN_SOURCE')
sources.append(martin / 'Sources/Martin/StringValue.swift')
subprocess.run(['xcrun','swiftc','-suppress-warnings','-Xcc','-I'+sdk+'/usr/include/libxml2',*map(str,sources),str(root/'Tests/MessageUTF8Smoke/main.swift'),'-lxml2','-o',str(out/'check')],check=True,timeout=180)
subprocess.run([str(out/'check')],check=True,timeout=30)
