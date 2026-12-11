"""Capture real Blabber simulator views with offline fictional accounts.

Use source matching an already validated release. A temporary Debug-only
bootstrap is appended locally, built, then removed; it never ships in the IPA.
"""
import json
import os
from pathlib import Path
import platform
import plistlib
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
patched = original.replace(needle, needle + '\n#if BLABBER_STORE_SCREENSHOTS && targetEnvironment(simulator)\n        return prepareStoreScreenshots()\n#else', 1)
# Close the compile-time branch at the end of willFinishLaunching.
patched = patched.replace('        return true\n    }\n    \n    func showSetup', '        return true\n#endif\n    }\n    \n    func showSetup', 1)
assert patched != original and '#endif\n    }\n' in patched

def run(args, timeout=180, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, timeout=timeout, **kwargs)

app = temp / 'store-simulator/Build/Products/Debug-iphonesimulator/Siskin.app'
build = ['xcodebuild', '-project', 'SiskinIM.xcodeproj', '-scheme', 'Siskin IM',
         '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', 'generic/platform=iOS Simulator',
         '-derivedDataPath', temp / 'store-simulator', '-clonedSourcePackagesDirPath', temp / 'siskin-packages',
         '-disableAutomaticPackageResolution', 'ARCHS=' + platform.machine(), 'ONLY_ACTIVE_ARCH=YES',
         'SWIFT_ACTIVE_COMPILATION_CONDITIONS=BLABBER_STORE_SCREENSHOTS',
         'CODE_SIGN_STYLE=Manual', 'DEVELOPMENT_TEAM=B7N29972VM',
         'CODE_SIGN_IDENTITY=' + os.environ.get('SIGNING_IDENTITY', '-'), 'build']
if os.environ.get('SCREENSHOT_REUSE_APP') != '1':
    try:
        source.write_text(patched + '\n' + (root / 'Tools/AppStoreScreenshotFixture.swift').read_text())
        try:
            run(build, timeout=1200)
        except subprocess.TimeoutExpired:
            # Xcode can stall after signing at ValidateEmbeddedBinary. Never recover
            # compilation errors, unsigned/partial apps or a missing fixture binary.
            run(['codesign', '--verify', '--deep', '--strict', app], timeout=30)
            required = {p.name for p in (root / 'SiskinIM').glob('*.sql')}
            if not required.issubset({p.name for p in app.glob('*.sql')}):
                raise SystemExit('Timed-out simulator build is missing schema resources')
            print('Completed simulator package is signature-verified after Xcode validation timeout', flush=True)
    finally:
        source.write_text(original)
app = temp / 'store-simulator/Build/Products/Debug-iphonesimulator/Siskin.app'
bundle = 'de.xmpp.blabber'
info = plistlib.loads((app / 'Info.plist').read_bytes())
# Xcode 16+ can put Debug code in a sidecar dylib and leave a tiny launcher.
executables = [app / info['CFBundleExecutable']] + list(app.glob('*.debug.dylib'))
if not any(b'store-screenshot-ready' in path.read_bytes() for path in executables):
    raise SystemExit('Screenshot bootstrap was not compiled; check the explicit BLABBER_STORE_SCREENSHOTS flag')
# Xcode embeds simulator entitlements in __TEXT,__entitlements and signs the
# launcher/extension with an EMPTY real entitlement list. Recreate that exact
# layout; adding device-style entitlements to the signature blocks launch.
empty_entitlements = temp / 'screenshot-simulator-empty.entitlements'
empty_entitlements.write_bytes(plistlib.dumps({}))
for bundle_path in list((app / 'PlugIns').glob('*.appex')) + [app]:
    run(['codesign', '--force', '--sign', '-', '--entitlements', empty_entitlements, '--timestamp=none', bundle_path])
run(['codesign', '--verify', '--deep', '--strict', app])
runtimes = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'runtimes', '--json']))['runtimes']
available = [r for r in runtimes if r.get('isAvailable') and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-')]
stable = [r for r in available if r['version'].startswith('18.')]
if not available:
    raise SystemExit('No installed iOS simulator runtime')
runtime = max(stable or available, key=lambda r: tuple(map(int, r['version'].split('.'))))['identifier']
types = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devicetypes', '--json']))['devicetypes']
# Create disposable devices instead of assuming older models are pre-created.
devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '--json']))['devices'].get(runtime, [])
for family, wanted in [('iphone', ['iPhone 16 Plus', 'iPhone 14 Plus', 'iPhone 13 Pro Max']),
                       ('ipad', ['iPad Pro 13-inch (M4)', 'iPad Pro (12.9-inch) (6th generation)'])]:
    kind = next((t for name in wanted for t in types if t['name'] == name), None)
    if kind is None:
        raise SystemExit('Missing supported App Store simulator type: ' + family)
    existing = next((d for name in wanted for d in devices if d['name'] == name), None)
    created_here = existing is None
    identifier = (subprocess.check_output(['xcrun', 'simctl', 'create', 'Blabber Store ' + family, kind['identifier'], runtime], text=True).strip()
                  if created_here else existing['udid'])
    device = {'name': kind['name'] if created_here else existing['name']}
    print('Store screenshots:', family, runtime, device['name'], flush=True)
    try:
        if created_here or existing['state'] != 'Booted':
            run(['xcrun', 'simctl', 'boot', identifier])
        run(['xcrun', 'simctl', 'bootstatus', identifier, '-b'], timeout=300)
        run(['xcrun', 'simctl', 'status_bar', identifier, 'override', '--time', '9:41', '--dataNetwork', 'wifi', '--wifiMode', 'active', '--wifiBars', '3', '--batteryState', 'charged', '--batteryLevel', '100'])
        install_test_app(identifier, app, bundle)
        container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', identifier, bundle, 'data'], text=True).strip())
        ready = container / 'Documents/store-screenshot-ready'
        stage = container / 'Documents/store-screenshot-stage'
        for index, scene in enumerate(['chats', 'conversation', 'calls']):
            # There is no process to terminate before the first launch. On a
            # cold simulator, that unnecessary LaunchServices lookup can hang.
            ready.unlink(missing_ok=True)
            log_path = output / (family + '-' + scene + '.console.log')
            with log_path.open('w') as console:
                launched = subprocess.Popen(['xcrun', 'simctl', 'launch', '--console', '--terminate-running-process', identifier, bundle, '-AppleLanguages', '(de)', '-AppleLocale', 'de_DE', scene], stdout=console, stderr=subprocess.STDOUT)
                deadline = time.monotonic() + 150
                while not ready.exists() and time.monotonic() < deadline and launched.poll() is None:
                    time.sleep(1)
                if not ready.exists() or ready.read_text() != scene:
                    print('Last bootstrap stage:', stage.read_text() if stage.exists() else 'application did not enter screenshot bootstrap', flush=True)
                    print(log_path.read_text(errors='replace')[-16000:], flush=True)
                    device_home = Path.home() / 'Library/Developer/CoreSimulator/Devices' / identifier / 'data'
                    for crash_root in [Path.home() / 'Library/Logs/DiagnosticReports', device_home / 'Library/Logs/CrashReporter']:
                        if crash_root.exists():
                            for crash in list(crash_root.glob('Siskin*'))[-3:]:
                                if crash.is_file():
                                    print('Crash report:', crash.name, crash.read_text(errors='replace')[-24000:], flush=True)
                    try:
                        probe = subprocess.run(['xcrun', 'simctl', 'spawn', identifier, 'log', 'show', '--last', '1m', '--style', 'compact', '--predicate', 'process == "Siskin" OR process == "SpringBoard" OR process == "runningboardd"'], capture_output=True, text=True, timeout=30)
                    except subprocess.TimeoutExpired as error:
                        probe = subprocess.CompletedProcess([], 1, (error.stdout or b'').decode(errors='replace') if isinstance(error.stdout, bytes) else (error.stdout or ''), 'Simulator log query timed out')
                    relevant = [line for line in probe.stdout.splitlines() if any(word in line.lower() for word in ['siskin', 'denied', 'codesign', 'signature', 'launch failed', 'failed to', 'invalid', 'error'])]
                    print('\n'.join(relevant[-100:]), probe.stderr[-2000:], flush=True)
                    if launched.poll() is None:
                        launched.terminate()
                    raise SystemExit('Blabber did not render screenshot scene: ' + scene)
            run(['xcrun', 'simctl', 'io', identifier, 'screenshot', output / (family + '-' + scene + '.png')])
            run(['xcrun', 'simctl', 'terminate', identifier, bundle], timeout=90)
            try:
                launched.wait(timeout=15)
            except subprocess.TimeoutExpired:
                launched.terminate()
    finally:
        subprocess.run(['xcrun', 'simctl', 'shutdown', identifier], timeout=45, capture_output=True)
        if created_here:
            run(['xcrun', 'simctl', 'delete', identifier], timeout=45)
print('Store screenshots captured from actual UIKit views without a live account', flush=True)
