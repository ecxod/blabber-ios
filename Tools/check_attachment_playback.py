"""Run the production attachment player/gesture components in an iOS Simulator.

A small standalone app avoids compiling a second full copy of Blabber. It uses
synthetic audio, and replaces only database/file lookup with fixture models.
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


def run(args, **kwargs):
    print("Runtime check:", " ".join(map(str, args[:5])), flush=True)
    return subprocess.run(args, check=True, timeout=kwargs.pop("timeout", 180), **kwargs)


root = Path(__file__).resolve().parents[1]
output = Path(os.environ['RUNNER_TEMP']) / 'attachment-playback-smoke'
output.mkdir(parents=True, exist_ok=True)
app = output / 'derived/Build/Products/Debug-iphonesimulator/AttachmentPlaybackSmoke.app'
sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
arch = platform.machine()
if arch not in {'x86_64', 'arm64'}:
    raise SystemExit('Unsupported simulator host architecture')
roster_fixture = output / 'RosterLifecycleChecks.swift'
providers = []
for name in ['RosterProviderGrouped.swift', 'RosterProviderFlat.swift']:
    source = (root / 'SiskinIM/roster' / name).read_text()
    # Keep the actual update/batch logic. Only imports and access levels differ
    # inside the isolated fixture namespace, which supplies synthetic accounts.
    source = re.sub(r'^import .*$', '', source, flags=re.MULTILINE)
    providers.append(re.sub(r'\bpublic\s+', '', source))
template = (root / 'Tests/AttachmentPlaybackSmoke/RosterLifecycleChecks.swift').read_text()
roster_fixture.write_text(template.replace('// INSERT_PRODUCTION_ROSTER_PROVIDERS', '\n'.join(providers)))
composer_fixture = output / 'ProductionComposer.swift'
composer_source = (root / 'SiskinIM/chat/ChatViewInputBar.swift').read_text()
assert composer_source.count('\nimport AVFoundation\n') == 1
# Exercise the exact production composer and delegate. The recorder UI is not
# involved in these checks and is replaced by a no-audio-access fixture.
composer_fixture.write_text(composer_source.split('\nimport AVFoundation\n', 1)[0])
sources = [
    'Tests/AttachmentPlaybackSmoke/main.swift',
    'Tests/AttachmentPlaybackSmoke/OpenPGPChecks.swift',
    'Tests/AttachmentPlaybackSmoke/OTRKeychainChecks.swift',
    'SiskinIM/otr/OTRCrypto.swift',
    'SiskinIM/otr/OTRKeyStore.swift',
    'Tests/AttachmentPlaybackSmoke/MessageSearchChecks.swift',
    'Tests/AttachmentPlaybackSmoke/ChatKeyImportChecks.swift',
    'Tests/AttachmentPlaybackSmoke/ICEPeerConnectionChecks.swift',
    'Tests/AttachmentPlaybackSmoke/CallAudioChecks.swift',
    'Tests/AttachmentPlaybackSmoke/ComposerInputChecks.swift',
    str(composer_fixture),
    str(roster_fixture),
    'SiskinIM/util/Array+IndexChanges.swift',
    'SiskinIM/util/AudioSession.swift',
    'SiskinIM/voip/ICEServerURI.swift',
    'SiskinIM/openpgp/OpenPGPChatKey.swift',
    'SiskinIM/conversation/MessageBubbleGrouping.swift',
    'Tests/AttachmentPlaybackSmoke/BubbleGroupingChecks.swift',
    'Tests/AttachmentPlaybackSmoke/SketchChecks.swift',
    'Tests/AttachmentPlaybackSmoke/LegacyOpenPGPChecks.swift',
    'SiskinIM/openpgp/OpenPGPLegacyPayload.swift',
    'SiskinIM/openpgp/OpenPGPKeyserverIndex.swift',
    'SiskinIM/reactions/MessageReactionControls.swift',
    'SiskinIM/chat/SketchViewController.swift',
    'SiskinIM/ui/BlabberHeaderStyle.swift',
    'SiskinIM/search/MessageSearchQuery.swift',
    'SiskinIM/openpgp/OpenPGPCrypto.swift',
    'SiskinIM/openpgp/OpenPGPKeyStore.swift',
    'SiskinIM/conversation/AttachmentTapInteraction.swift',
    'SiskinIM/conversation/AttachmentContentView.swift',
    'SiskinIM/conversation/AttachmentMediaKind.swift',
    'SiskinIM/conversation/AttachmentPreviewLoader.swift',
    'SiskinIM/chat/VoiceRecordingState.swift',
    'SiskinIM/chat/ConversationKeyboardTextView.swift',
    'SiskinIM/ui/GroupNameAppearance.swift',
    'SiskinIM/ui/BlabberIconStyle.swift',
    'SiskinIM/contacts/OMEMOIdentityTableViewCell.swift',
]
bundle = 'de.xmpp.blabber.attachment-smoke'
info = output / 'SmokeInfo.plist'
info.write_bytes(plistlib.dumps({
    'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'AttachmentPlaybackSmoke',
    'CFBundleName': 'AttachmentPlaybackSmoke', 'CFBundleVersion': '1',
    'CFBundleShortVersionString': '1.0', 'CFBundlePackageType': 'APPL',
    'OpenPGPKeychainAccessGroup': 'B7N29972VM.de.xmpp.blabber.openpgp',
    'MinimumOSVersion': '13.0', 'LSRequiresIPhoneOS': True, 'UIDeviceFamily': [1],
}))
entitlements = output / 'smoke.entitlements'
entitlements.write_bytes(plistlib.dumps({
    'application-identifier': 'B7N29972VM.' + bundle,
    'get-task-allow': True,
    'com.apple.developer.team-identifier': 'B7N29972VM',
    'keychain-access-groups': ['B7N29972VM.de.xmpp.blabber.openpgp'],
}))
identity = os.environ.get('SIGNING_IDENTITY')
if not identity:
    raise SystemExit('Native Keychain smoke test requires the installed Apple signing identity')
audio = output / 'audio.m4a'
shutil.copyfile(root / 'Tests/fixtures/chat-media/quiet-loud.m4a', audio)
rtc = root / 'Frameworks/WebRTC.xcframework'
rtc_info = plistlib.loads((rtc / 'Info.plist').read_bytes())
rtc_slice = next(lib for lib in rtc_info['AvailableLibraries'] if lib['SupportedPlatform'] == 'ios' and lib.get('SupportedPlatformVariant') == 'simulator' and arch in lib['SupportedArchitectures'])
rtc_framework = rtc / rtc_slice['LibraryIdentifier'] / rtc_slice['LibraryPath']
project = create_project(output, [root / name for name in sources], audio,
                         Path(os.environ['RUNNER_TEMP']) / 'blabber-openpgp-native/simulator.a',
                         Path(os.environ['RUNNER_TEMP']) / 'blabber-openpgp-native/headers', info, entitlements,
                         resources=[root / 'SiskinIM/message-search-index.sql'], frameworks=[rtc_framework])
run(['xcodebuild', '-project', str(project), '-scheme', 'AttachmentPlaybackSmoke', '-configuration', 'Debug',
     '-sdk', 'iphonesimulator', '-destination', 'generic/platform=iOS Simulator',
     '-derivedDataPath', str(output / 'derived'), 'ARCHS=' + arch, 'ONLY_ACTIVE_ARCH=YES',
     'CODE_SIGN_IDENTITY=' + identity, 'build'], timeout=240)
run(['codesign', '--verify', '--deep', '--strict', str(app)])
devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '--json']))['devices']
candidates = [(runtime, d) for runtime, entries in devices.items() for d in entries
              if 'iOS' in runtime and d.get('isAvailable') and 'iPhone' in d['name']]
if not candidates:
    raise SystemExit('No installed iPhone simulator runtime')
def version(pair):
    return tuple(map(int, re.findall(r'\d+', pair[0])))
# UIKit/player behavior does not require the newest OS. The preinstalled iOS 18
# runtime is much lighter on Intel runners than a cold iOS 26 data migration.
stable = [pair for pair in candidates if version(pair)[0] == 18]
pool = stable or candidates
booted = [pair for pair in pool if pair[1]['state'] == 'Booted']
runtime, device = max(booted or pool, key=lambda pair: (version(pair), 'SE' in pair[1]['name'], 'Pro' not in pair[1]['name']))
print('Selected simulator:', runtime, device['name'], flush=True)
identifier = device['udid']
started_here = True
try:
    # Hosted macOS runners may leave an iOS 18 simulator in Data Migration or
    # Waiting on System App. Erase the disposable runner device before booting
    # so the native smoke test never inherits a stale CoreSimulator state.
    if device['state'] == 'Booted':
        run(['xcrun', 'simctl', 'shutdown', identifier], timeout=90)
    run(['xcrun', 'simctl', 'erase', identifier], timeout=180)
    run(['xcrun', 'simctl', 'boot', identifier])
    run(['xcrun', 'simctl', 'bootstatus', identifier, '-b'], timeout=300)
    install_test_app(identifier, app, bundle)
    data = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', identifier, bundle, 'data'], text=True).strip())
    result = data / 'Documents' / 'result.txt'
    result.unlink(missing_ok=True)
    progress = data / 'Documents' / 'progress.txt'
    progress.unlink(missing_ok=True)
    # A cold CoreSimulator may report booted before SpringBoard accepts its
    # first launch request. Retry only a rejected service request; the actual
    # crypto/audio PASS result is still mandatory on every accepted launch.
    for attempt in range(3):
        launched = subprocess.run(['xcrun', 'simctl', 'launch', identifier, bundle],
                                 capture_output=True, text=True, timeout=180)
        print(launched.stdout, flush=True)
        if launched.returncode == 0:
            break
        print(launched.stderr, flush=True)
        if result.exists():
            raise SystemExit(result.read_text())
        if attempt == 2 or 'FBSOpenApplicationServiceErrorDomain' not in launched.stderr:
            subprocess.run(['codesign', '-dvv', str(app)], timeout=30)
            try:
                installed = subprocess.check_output(['xcrun', 'simctl', 'get_app_container', identifier, bundle, 'app'], text=True).strip()
                probe = subprocess.run(['xcrun', 'simctl', 'spawn', identifier, installed + '/AttachmentPlaybackSmoke'], capture_output=True, text=True, timeout=15)
                print('Direct-launch diagnostic:', probe.returncode, probe.stdout, probe.stderr, flush=True)
            except subprocess.TimeoutExpired as error:
                print('Direct-launch diagnostic timed out:', error.stdout, error.stderr, flush=True)
            try:
                subprocess.run(['xcrun', 'simctl', 'spawn', identifier, 'log', 'show', '--last', '4m',
                            '--style', 'compact', '--predicate',
                            'process == "AttachmentPlaybackSmoke" OR eventMessage CONTAINS[c] "de.xmpp.blabber.attachment-smoke"'], timeout=20)
            except subprocess.TimeoutExpired:
                print('System log diagnostic timed out', flush=True)
            if result.exists():
                raise SystemExit(result.read_text())
            raise SystemExit('Simulator rejected the native test app launch')
        time.sleep(8)

    last_progress = None
    deadline = time.monotonic() + 180
    while time.monotonic() < deadline:
        if progress.exists():
            stage = progress.read_text()
            if stage != last_progress:
                print('Native test progress:', stage, flush=True)
                (output / 'progress.txt').write_text(stage)
                last_progress = stage
        if result.exists():
            message = result.read_text()
            if not message.startswith('PASS:'):
                raise SystemExit(message)
            print(message, flush=True)
            break
        time.sleep(1)
    else:
        try:
            subprocess.run(['xcrun', 'simctl', 'spawn', identifier, 'log', 'show', '--last', '2m',
                            '--style', 'compact', '--predicate', 'process == "AttachmentPlaybackSmoke"'], timeout=20)
        except subprocess.TimeoutExpired:
            print('Simulator log service also timed out', flush=True)
        for report in (Path.home() / 'Library/Logs/DiagnosticReports').glob('AttachmentPlaybackSmoke*'):
            shutil.copyfile(report, output / report.name)
        raise SystemExit('Attachment playback runtime test timed out; last stage: ' + (last_progress or 'app launch'))
finally:
    for command in ([['xcrun', 'simctl', 'terminate', identifier, bundle]] +
                    ([['xcrun', 'simctl', 'shutdown', identifier]] if started_here else [])):
        try:
            subprocess.run(command, capture_output=True, timeout=30)
        except subprocess.TimeoutExpired:
            print('Simulator cleanup timed out; preserving the original test result', flush=True)
