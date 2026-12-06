"""Capture real Blabber simulator views with offline fictional accounts.

Run only after archiving and verifying the release IPA. A temporary Debug-only
bootstrap is appended locally, built, then removed; it cannot ship in that IPA.
"""
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import time
from simulator_install import install_test_app

root = Path(__file__).resolve().parents[1]
temp = Path(os.environ['RUNNER_TEMP'])
output = temp / 'app-store-screenshots'
output.mkdir(exist_ok=True)
source = root / 'SiskinIM/AppDelegate.swift'
original = source.read_text()
assert 'prepareStoreScreenshots' not in original
needle = 'func application(_ application: UIApplication, willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {'
assert original.count(needle) == 1
patched = original.replace(needle, needle + '\n#if DEBUG && targetEnvironment(simulator)\n        return prepareStoreScreenshots()\n#else', 1)
# Close the compile-time branch at the end of willFinishLaunching.
patched = patched.replace('        return true\n    }\n    \n    func showSetup', '        return true\n#endif\n    }\n    \n    func showSetup', 1)
assert patched != original and '#endif\n    }\n' in patched

def run(args, timeout=180, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, timeout=timeout, **kwargs)

try:
    source.write_text(patched + '\n' + (root / 'Tools/AppStoreScreenshotFixture.swift').read_text())
    run(['xcodebuild', '-project', 'SiskinIM.xcodeproj', '-scheme', 'Siskin IM',
         '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', 'generic/platform=iOS Simulator',
         '-derivedDataPath', temp / 'store-simulator', '-clonedSourcePackagesDirPath', temp / 'siskin-packages',
         '-disableAutomaticPackageResolution', 'ARCHS=' + platform.machine(), 'ONLY_ACTIVE_ARCH=YES',
         'CODE_SIGN_STYLE=Manual', 'DEVELOPMENT_TEAM=B7N29972VM',
         'CODE_SIGN_IDENTITY=' + os.environ['SIGNING_IDENTITY'], 'build'], timeout=720)
finally:
    source.write_text(original)

app = temp / 'store-simulator/Build/Products/Debug-iphonesimulator/Siskin.app'
bundle = 'de.xmpp.siskin'
run(['codesign', '--verify', '--deep', '--strict', app])
listing = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '--json']))['devices']
devices = [(runtime, d) for runtime, entries in listing.items() for d in entries
           if 'iOS' in runtime and d.get('isAvailable')]
# Standard App Store slots: 6.5-inch iPhone and 13-inch iPad.
for family, wanted in [('iphone', ['iPhone 14 Plus', 'iPhone 13 Pro Max', 'iPhone 11 Pro Max']),
                       ('ipad', ['iPad Pro 13-inch (M4)', 'iPad Pro (12.9-inch) (6th generation)'])]:
    candidates = [(r, d) for r, d in devices if d['name'] in wanted]
    if not candidates:
        raise SystemExit('Missing App Store simulator family: ' + family)
    stable = [pair for pair in candidates if re.search(r'iOS-18-', pair[0])]
    runtime, device = max(stable or candidates, key=lambda pair: pair[0])
    identifier = device['udid']
    print('Store screenshots:', family, runtime, device['name'], flush=True)
    started_here = device['state'] != 'Booted'
    try:
        if started_here:
            run(['xcrun', 'simctl', 'boot', identifier])
        run(['xcrun', 'simctl', 'bootstatus', identifier, '-b'], timeout=300)
        run(['xcrun', 'simctl', 'status_bar', identifier, 'override', '--time', '9:41', '--dataNetwork', 'wifi', '--wifiMode', 'active', '--wifiBars', '3', '--batteryState', 'charged', '--batteryLevel', '100'])
        install_test_app(identifier, app, bundle)
        container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', identifier, bundle, 'data'], text=True).strip())
        ready = container / 'Documents/store-screenshot-ready'
        for scene in ['chats', 'conversation', 'calls']:
            subprocess.run(['xcrun', 'simctl', 'terminate', identifier, bundle], capture_output=True, timeout=30)
            ready.unlink(missing_ok=True)
            run(['xcrun', 'simctl', 'launch', identifier, bundle, '-AppleLanguages', '(de)', '-AppleLocale', 'de_DE', scene])
            deadline = time.monotonic() + 45
            while not ready.exists() and time.monotonic() < deadline:
                time.sleep(1)
            if not ready.exists() or ready.read_text() != scene:
                raise SystemExit('Blabber did not render screenshot scene: ' + scene)
            run(['xcrun', 'simctl', 'io', identifier, 'screenshot', output / (family + '-' + scene + '.png')])
    finally:
        if started_here:
            run(['xcrun', 'simctl', 'shutdown', identifier], timeout=45)
print('Store screenshots captured from actual UIKit views without a live account', flush=True)
