"""Run the production composer in isolated iPhone/iPad UIKit apps on the M1."""
import json
import os
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
import time
from native_smoke_project import create_project


def run(args, **kw):
    return subprocess.run(list(map(str, args)), check=True, timeout=kw.pop('timeout', 240), **kw)


if platform.system() != 'Darwin' or platform.machine() != 'arm64':
    raise SystemExit('Run message quote UI checks on the M1')
root = Path(__file__).resolve().parents[1]
out = Path(os.environ.get('RUNNER_TEMP', '/tmp')) / 'blabber-message-quote-checks'
out.mkdir(parents=True, exist_ok=True)
bundle = 'de.xmpp.blabber.message-quote-tests'
info = out / 'Info.plist'
info.write_bytes(plistlib.dumps(dict(
    CFBundleIdentifier=bundle, CFBundleExecutable='AttachmentPlaybackSmoke',
    CFBundleName='Message quote checks', CFBundlePackageType='APPL', CFBundleVersion='1',
    CFBundleShortVersionString='1.0', MinimumOSVersion='15.0', LSRequiresIPhoneOS=True,
    UILaunchScreen={}, UIDeviceFamily=[1, 2],
    UIApplicationSceneManifest={'UIApplicationSupportsMultipleScenes': False, 'UISceneConfigurations': {
        'UIWindowSceneSessionRoleApplication': [{'UISceneConfigurationName': 'Tests', 'UISceneDelegateClassName': 'AttachmentPlaybackSmoke.SceneDelegate'}]}})))
entitlements = out / 'empty.entitlements'
entitlements.write_bytes(plistlib.dumps({}))
audio = out / 'audio.m4a'
shutil.copy2(root / 'Tests/fixtures/chat-media/quiet-loud.m4a', audio)
c = out / 'empty.c'
c.write_text('void blabber_composer_fixture(void) {}\n')
sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
run(['xcrun', 'clang', '-target', 'arm64-apple-ios15.0-simulator', '-isysroot', sdk, '-c', c, '-o', out / 'empty.o'])
run(['xcrun', 'ar', '-rcs', out / 'empty.a', out / 'empty.o'])
sources = [root / p for p in [
    'Tests/MessageQuoteSmoke/Support.swift', 'Tests/MessageQuoteSmoke/FixtureApp.swift',
    'SiskinIM/chat/ChatViewInputBar.swift', 'SiskinIM/chat/ConversationKeyboardTextView.swift',
    'SiskinIM/chat/VoiceRecordingState.swift', 'SiskinIM/ui/MessageTextView.swift',
    'SiskinIM/ui/BlabberIconStyle.swift', 'SiskinIM/ui/BlabberHeaderStyle.swift',
    'SiskinIM/conversation/MessageQuote.swift', 'SiskinIM/conversation/MessageQuoteComposer.swift',
    'SiskinIM/conversation/MessageTextSelectionController.swift', 'SiskinIM/conversation/QuotedAttachmentPreviewView.swift',
    'SiskinIM/conversation/AttachmentMediaKind.swift', 'SiskinIM/conversation/AttachmentPreviewLoader.swift']]

project = create_project(out, sources, audio, out / 'empty.a', out, info, entitlements)
with (out / 'build.log').open('w') as log:
    run(['xcodebuild', '-project', project, '-scheme', 'AttachmentPlaybackSmoke', '-configuration', 'Debug',
         '-sdk', 'iphonesimulator', '-destination', 'generic/platform=iOS Simulator', '-derivedDataPath', out / 'derived',
         'ARCHS=arm64', 'ONLY_ACTIVE_ARCH=YES', 'IPHONEOS_DEPLOYMENT_TARGET=15.0', 'TARGETED_DEVICE_FAMILY=1,2',
         'DEVELOPMENT_TEAM=', 'CODE_SIGN_IDENTITY=-', 'PRODUCT_BUNDLE_IDENTIFIER=' + bundle, 'build'], stdout=log, stderr=subprocess.STDOUT)
app = out / 'derived/Build/Products/Debug-iphonesimulator/AttachmentPlaybackSmoke.app'
runtimes = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'runtimes', '--json']))['runtimes']
runtime = next(r['identifier'] for r in runtimes if r.get('isAvailable') and r['name'].startswith('iOS'))
types = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devicetypes', '--json']))['devicetypes']
for family in ['iPhone', 'iPad']:
    kind = next(t['identifier'] for t in types if t['name'].startswith(family) and ('18 Pro' in t['name'] if family == 'iPhone' else 'mini (A20' in t['name']))
    device = subprocess.check_output(['xcrun', 'simctl', 'create', 'Blabber message quote checks ' + family, kind, runtime], text=True).strip()
    try:
        run(['xcrun', 'simctl', 'boot', device])
        run(['xcrun', 'simctl', 'bootstatus', device, '-b'], timeout=300, capture_output=True)
        run(['xcrun', 'simctl', 'install', device, app])
        run(['xcrun', 'simctl', 'launch', device, bundle])
        data = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', device, bundle, 'data'], text=True).strip()) / 'Documents'
        result = data / 'result.txt'
        deadline = time.monotonic() + 100
        while time.monotonic() < deadline and not result.exists():
            time.sleep(0.4)
        if not result.exists():
            progress = data / 'progress.txt'
            raise RuntimeError(f'{family}: no result, stage: ' + (progress.read_text() if progress.exists() else 'startup'))
        for png in data.glob('*.png'):
            shutil.copy2(png, out / (family + '-' + png.name))
        message = result.read_text()
        (out / (family + '-result.txt')).write_text(message)
        print(family, message, flush=True)
        if not message.startswith('PASS:'):
            raise RuntimeError(message)
    finally:
        subprocess.run(['xcrun', 'simctl', 'shutdown', device], capture_output=True, timeout=45)
        subprocess.run(['xcrun', 'simctl', 'delete', device], capture_output=True, timeout=45)
