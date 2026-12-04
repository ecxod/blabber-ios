#!/usr/bin/env python3
"""Install reviewed manifests in checksum-pinned SDK slices before Xcode signing."""
from pathlib import Path
import shutil

root = Path(__file__).resolve().parents[1]
for name in ['OpenSSL', 'WebRTC']:
    source = root / 'Privacy' / name / 'PrivacyInfo.xcprivacy'
    slices = list((root / 'Frameworks' / (name + '.xcframework')).rglob(name + '.framework'))
    if not slices:
        raise SystemExit('Download pinned SDK before installing privacy manifest: ' + name)
    for bundle in slices:
        destination = bundle / 'PrivacyInfo.xcprivacy'
        if destination.exists() and destination.read_bytes() != source.read_bytes():
            raise SystemExit('SDK already supplies a different manifest; review it before replacing: ' + str(bundle))
        shutil.copyfile(source, destination)
    print('Installed reviewed privacy manifest:', name, 'slices:', len(slices))
