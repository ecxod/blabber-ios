"""Exercise the production emoji picker/context layout in an ad-hoc signed Simulator app.

No signing certificate, Keychain access, XMPP account or network is used by the app.
"""
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import time

from native_smoke_project import create_project
from simulator_install import install_test_app


def run(args, timeout=180, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, timeout=timeout, **kwargs)


root = Path(__file__).resolve().parents[1]
output = Path(os.environ['RUNNER_TEMP']) / 'emoji-ui-checks'
output.mkdir(parents=True, exist_ok=True)
bundle = 'de.xmpp.blabber.emoji-smoke'
info = output / 'Info.plist'
info.write_bytes(plistlib.dumps({
    'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'AttachmentPlaybackSmoke',
    'CFBundleName': 'Emoji checks', 'CFBundlePackageType': 'APPL',
    'CFBundleVersion': '1', 'CFBundleShortVersionString': '1.0',
    'MinimumOSVersion': '13.0', 'LSRequiresIPhoneOS': True,
    'UILaunchScreen': {}, 'UIDeviceFamily': [1],
}))
entitlements = output / 'empty.entitlements'
entitlements.write_bytes(plistlib.dumps({}))
audio = output / 'audio.m4a'
audio.write_bytes(b'')  # Unused by this fixture; the shared project generator accepts an audio resource.
sources = [root / path for path in [
    'Tests/EmojiPickerSmoke/main.swift', 'SiskinIM/reactions/EmojiCatalog.swift',
    'SiskinIM/reactions/EmojiPickerViewController.swift', 'SiskinIM/reactions/MessageReactionControls.swift',
    'SiskinIM/reactions/MessageReactionContextController.swift', 'SiskinIM/conversation/EmojiMessagePresentation.swift',
]]
project = create_project(output, sources, audio,
    Path(os.environ['RUNNER_TEMP']) / 'blabber-openpgp-native/simulator.a',
    Path(os.environ['RUNNER_TEMP']) / 'blabber-openpgp-native/headers', info, entitlements,
    resources=[root / 'SiskinIM/reactions/EmojiCatalog.json', root / 'SiskinIM/reactions/Unicode-LICENSE.txt'])
run(['xcodebuild', '-project', project, '-scheme', 'AttachmentPlaybackSmoke',
    '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', 'generic/platform=iOS Simulator',
    '-derivedDataPath', output / 'derived', 'ARCHS=' + platform.machine(), 'ONLY_ACTIVE_ARCH=YES',
    'DEVELOPMENT_TEAM=', 'CODE_SIGN_IDENTITY=-', 'PRODUCT_BUNDLE_IDENTIFIER=' + bundle, 'build'], timeout=240)
app = output / 'derived/Build/Products/Debug-iphonesimulator/AttachmentPlaybackSmoke.app'
# Use the production German UI strings in the preview fixture as well.
localization = app / 'de.lproj'
localization.mkdir(exist_ok=True)
shutil.copy2(root / 'SiskinIM/localization/de.lproj/Localizable.strings', localization / 'Localizable.strings')
run(['codesign', '--force', '--deep', '--sign', '-', app])
run(['codesign', '--verify', '--deep', '--strict', app])
devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '--json']))['devices']
candidates = [(runtime, d) for runtime, entries in devices.items() for d in entries
              if 'iOS' in runtime and d.get('isAvailable') and 'iPhone' in d['name']]
if not candidates:
    raise SystemExit('No installed iPhone simulator runtime')
def version(pair):
    return tuple(map(int, re.findall(r'\d+', pair[0])))
pool = [pair for pair in candidates if version(pair)[0] == 18] or candidates
runtime, device = max(pool, key=lambda pair: (pair[1]['state'] == 'Booted', 'SE' in pair[1]['name'], version(pair)))
identifier = device['udid']
started_here = device['state'] != 'Booted'
launcher = None
try:
    if started_here:
        run(['xcrun', 'simctl', 'erase', identifier])
        run(['xcrun', 'simctl', 'boot', identifier])
        run(['xcrun', 'simctl', 'bootstatus', identifier, '-b'], timeout=300)
    install_test_app(identifier, app, bundle)
    data = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', identifier, bundle, 'data'], text=True).strip())
    result = data / 'Documents/result.txt'
    result.unlink(missing_ok=True)
    with (output / 'launch.log').open('w') as log:
        launcher = subprocess.Popen(['xcrun', 'simctl', 'launch', '--console', '--terminate-running-process', identifier, bundle, '-AppleLanguages', '(de)', '-AppleLocale', 'de_DE'], stdout=log, stderr=subprocess.STDOUT)
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline and not result.exists():
        time.sleep(0.25)
    for path in (data / 'Documents').glob('*.png'):
        shutil.copy2(path, output / path.name)
    progress = data / 'Documents/progress.txt'
    if progress.exists():
        shutil.copy2(progress, output / 'progress.txt')
    if not result.exists():
        if progress.exists():
            print('Last emoji UI stage:', progress.read_text())
        print((output / 'launch.log').read_text(errors='replace')[-6000:])
        raise SystemExit('Emoji UI checks did not finish within 90 seconds')
    message = result.read_text()
    (output / 'result.txt').write_text(message)
    print(message)
    if not message.startswith('PASS:'):
        raise SystemExit(1)
finally:
    if launcher is not None and launcher.poll() is None:
        launcher.terminate()
        launcher.wait(timeout=15)
    if started_here:
        subprocess.run(['xcrun', 'simctl', 'shutdown', identifier], timeout=45)
