#!/usr/bin/env python3
"""Install reviewed manifests in checksum-pinned SDK slices before Xcode signing."""
from pathlib import Path
import shutil


def install_manifest(source, bundle):
    # Versioned macOS frameworks must keep resources under Resources, which is
    # normally a symlink to Versions/Current/Resources. A file at the framework
    # root makes codesign reject it as unsealed contents. iOS bundles are flat.
    destination = (bundle / 'Resources' if (bundle / 'Versions').is_dir() else bundle) / 'PrivacyInfo.xcprivacy'
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists() and destination.read_bytes() != source.read_bytes():
        raise ValueError('SDK already supplies a different manifest; review it before replacing: ' + str(bundle))
    shutil.copyfile(source, destination)
    return destination


def main():
    root = Path(__file__).resolve().parents[1]
    for name in ['OpenSSL', 'WebRTC']:
        source = root / 'Privacy' / name / 'PrivacyInfo.xcprivacy'
        slices = list((root / 'Frameworks' / (name + '.xcframework')).rglob(name + '.framework'))
        if not slices:
            raise SystemExit('Download pinned SDK before installing privacy manifest: ' + name)
        for bundle in slices:
            install_manifest(source, bundle)
        print('Installed reviewed privacy manifest:', name, 'slices:', len(slices))


if __name__ == '__main__':
    main()
