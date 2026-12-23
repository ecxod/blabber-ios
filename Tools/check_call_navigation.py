"""Exercise the production call-navigation coordinator in isolated UIKit apps on the M1."""
import json, os, plistlib, shutil, subprocess, time
from pathlib import Path
from native_smoke_project import create_project

root = Path(__file__).resolve().parents[1]
out = Path(os.environ.get('RUNNER_TEMP', '/tmp')) / 'blabber-call-navigation-checks'
out.mkdir(parents=True, exist_ok=True)
def run(args, **kw):
    return subprocess.run(list(map(str, args)), check=True, timeout=kw.pop('timeout',180), **kw)
info = out / 'Info.plist'
bundle = 'de.xmpp.blabber.call-navigation-tests'
info.write_bytes(plistlib.dumps(dict(CFBundleIdentifier=bundle, CFBundleExecutable='AttachmentPlaybackSmoke',
    CFBundleName='Call navigation checks', CFBundlePackageType='APPL', CFBundleVersion='1',
    CFBundleShortVersionString='1.0', MinimumOSVersion='15.0', LSRequiresIPhoneOS=True,
    UILaunchScreen={}, UIDeviceFamily=[1,2],
    UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes":False,"UISceneConfigurations":{"UIWindowSceneSessionRoleApplication":[{"UISceneConfigurationName":"Tests","UISceneDelegateClassName":"AttachmentPlaybackSmoke.SceneDelegate"}]}})))
entitlements=out/'empty.entitlements'; entitlements.write_bytes(plistlib.dumps({}))
# The shared fixture-project helper expects a static library; this contains only an unused no-op.
c = out/'empty.c'; c.write_text('void blabber_call_navigation_fixture(void) {}\n')
sdk=subprocess.check_output(['xcrun','--sdk','iphonesimulator','--show-sdk-path'],text=True).strip()
run(['xcrun','clang','-target','arm64-apple-ios15.0-simulator','-isysroot',sdk,'-c',c,'-o',out/'empty.o'])
run(['xcrun','ar','-rcs',out/'empty.a',out/'empty.o'])
audio=out/'audio.m4a'; shutil.copy2(root/'Tests/fixtures/chat-media/quiet-loud.m4a',audio)
project=create_project(out,[root/'SiskinIM/voip/ActiveCallNavigation.swift',root/'Tests/CallNavigationSmoke/FixtureApp.swift'],audio,out/'empty.a',out,info,entitlements)
with (out/'build.log').open('w') as log:
    run(['xcodebuild','-project',project,'-scheme','AttachmentPlaybackSmoke','-configuration','Debug','-sdk','iphonesimulator',
         '-destination','generic/platform=iOS Simulator','-derivedDataPath',out/'derived','ARCHS=arm64','ONLY_ACTIVE_ARCH=YES',
         'IPHONEOS_DEPLOYMENT_TARGET=15.0','TARGETED_DEVICE_FAMILY=1,2','DEVELOPMENT_TEAM=','CODE_SIGN_IDENTITY=-','build'],stdout=log,stderr=subprocess.STDOUT)
app=out/'derived/Build/Products/Debug-iphonesimulator/AttachmentPlaybackSmoke.app'
localization=app/'de.lproj';localization.mkdir(exist_ok=True)
shutil.copy2(root/'SiskinIM/localization/de.lproj/Localizable.strings',localization/'Localizable.strings')
run(['codesign','--force','--deep','--sign','-',app],capture_output=True)
runtimes=json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','--json']))['runtimes']
runtime=next(r['identifier'] for r in runtimes if r.get('isAvailable') and r['name'].startswith('iOS'))
types=json.loads(subprocess.check_output(['xcrun','simctl','list','devicetypes','--json']))['devicetypes']
for family in ['iPhone','iPad']:
    kind=next(t['identifier'] for t in types if t['name'].startswith(family) and ('18 Pro' in t['name'] if family=='iPhone' else 'mini (A20' in t['name']))
    device=subprocess.check_output(['xcrun','simctl','create','Blabber call navigation '+family,kind,runtime],text=True).strip()
    try:
        run(['xcrun','simctl','boot',device]);run(['xcrun','simctl','bootstatus',device,'-b'],timeout=300)
        run(['xcrun','simctl','install',device,app])
        run(['xcrun','simctl','launch',device,bundle,'-AppleLanguages','(de)','-AppleLocale','de_DE'])
        data=Path(subprocess.check_output(['xcrun','simctl','get_app_container',device,bundle,'data'],text=True).strip())/'Documents'
        result=data/'result.txt';deadline=time.monotonic()+70
        while time.monotonic()<deadline and not result.exists():time.sleep(.4)
        if not result.exists():
            progress=data/'progress.txt'
            print('Last progress:',progress.read_text() if progress.exists() else 'no app delegate execution',flush=True)
            logs=subprocess.run(['xcrun','simctl','spawn',device,'log','show','--last','2m','--predicate','process == "AttachmentPlaybackSmoke"','--style','compact'],capture_output=True,text=True,timeout=40)
            (out/(family+'-failure.log')).write_text(logs.stdout+logs.stderr)
            print(logs.stdout[-4500:],flush=True)
            raise RuntimeError('No UIKit result for '+family)
        message=result.read_text();(out/(family+'-result.txt')).write_text(message)
        for png in data.glob('*.png'):shutil.copy2(png,out/(family+'-'+png.name))
        print(family,message,flush=True)
        if not message.startswith('PASS:'):
            logs=subprocess.run(['xcrun','simctl','spawn',device,'log','show','--last','2m','--predicate','process == "AttachmentPlaybackSmoke"','--style','compact'],capture_output=True,text=True,timeout=40)
            (out/(family+'-failure.log')).write_text(logs.stdout+logs.stderr)
            raise RuntimeError(message)
    finally:
        subprocess.run(['xcrun','simctl','shutdown',device],capture_output=True,timeout=45)
        subprocess.run(['xcrun','simctl','delete',device],capture_output=True,timeout=45)
