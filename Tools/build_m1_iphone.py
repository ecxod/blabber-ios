#!/usr/bin/env python3
"""Build and sign Blabber only on the M1; use a private, local signing bundle.

The App Store Connect API key is deliberately not accepted here. Uploads run from
WSL after verifying the exported IPA. Source/profile adjustments stay in a private
archive checkout; the development checkout is not modified.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tarfile
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build-number', type=int, required=True)
    parser.add_argument('--signing-bundle', type=Path, default=Path.home()/'.config/blabber-build/signing.bundle')
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if platform.system() != 'Darwin' or platform.machine() != 'arm64' or os.geteuid() == 0:
        parser.error('Run as the development account on the Apple Silicon M1')
    if args.build_number <= 0 or not args.signing_bundle.is_file():
        parser.error('A positive build number and the approved local signing bundle are required')
    if args.signing_bundle.stat().st_mode & 0o077:
        parser.error('The signing bundle must be readable by its owner only')
    os.umask(0o077)
    root = Path(__file__).resolve().parents[1]
    def capture(command, **kw):
        return subprocess.check_output(list(map(str, command)), text=True, **kw).strip()
    source = capture(['git','rev-parse','HEAD'],cwd=root)
    if capture(['git','status','--porcelain','--untracked-files=no'],cwd=root):
        parser.error('Commit tracked source changes before building')
    output = args.output.resolve()
    if output == root or root in output.parents or output.exists():
        parser.error('Choose a new private output directory outside the source checkout')
    output.mkdir(parents=True, mode=0o700)
    stage = output/'source';stage.mkdir()
    archive = output/'source.tar'
    with archive.open('wb') as stream:
        subprocess.run(['git','archive','HEAD'],cwd=root,stdout=stream,check=True)
    with tarfile.open(archive) as stream:stream.extractall(stage,filter='data')
    archive.unlink()
    lock = Path('SiskinIM.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved')
    if (root/lock).exists():
        (stage/lock).parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/lock,stage/lock)
    for name in ['OpenSSL','WebRTC']:
        cached=(root/'Frameworks'/(name+'.xcframework')).resolve().parent/(name+'.xcframework.zip')
        if cached.exists():shutil.copy2(cached,stage/'Frameworks'/cached.name)
    env=os.environ.copy()
    env['PATH']='/opt/homebrew/bin:/opt/homebrew/opt/python@3.13/libexec/bin:'+env.get('PATH','')
    env['RUNNER_TEMP']=str(output/'work');Path(env['RUNNER_TEMP']).mkdir()
    env['GITHUB_ENV']=str(output/'signing-environment')
    def run(command, log, custom_env=None):
        print(log,flush=True)
        with (output/log).open('w') as stream:
            subprocess.run(list(map(str,command)),cwd=stage,env=custom_env or env,
                           stdout=stream,stderr=subprocess.STDOUT,check=True)
    # configure_signing never logs private command arguments. Do not pass its
    # credential environment on to Xcode or any build phase.
    signing_env=env.copy();signing_env['IOS_SIGNING_BUNDLE']=args.signing_bundle.read_text().strip()
    run(['python3','Tools/configure_signing.py'],'signing.log',signing_env)
    del signing_env
    identity=Path(env['GITHUB_ENV']).read_text().strip().removeprefix('SIGNING_IDENTITY=')
    if not re.fullmatch('[A-F0-9]{40}',identity):raise RuntimeError('Invalid installed signer fingerprint')
    env['SIGNING_IDENTITY']=identity
    run(['bash','Tools/check_apple_sdk.sh'],'sdk.log')
    run(['bash','update-frameworks.sh'],'frameworks.log')
    run(['python3','Tools/install_sdk_privacy.py'],'privacy.log')
    run(['bash','Tools/build_openpgp.sh'],'native-library.log')
    packages=Path.home()/'Library/Caches/M1Dev/BlabberSourcePackages'
    run(['xcodebuild','-resolvePackageDependencies','-project','SiskinIM.xcodeproj','-scheme','Siskin IM',
         '-clonedSourcePackagesDirPath',packages],'packages.log')
    run(['python3','Tools/sign_sdk_packages.py'],'sdk-signatures.log')
    archive_path=output/'Blabber.xcarchive'
    derived=Path.home()/'Library/Developer/Xcode/DerivedData/BlabberM1Release'
    run(['xcodebuild','-project','SiskinIM.xcodeproj','-scheme','Siskin IM','-configuration','Release',
         '-destination','generic/platform=iOS','-archivePath',archive_path,'-derivedDataPath',derived,
         '-clonedSourcePackagesDirPath',packages,'-disableAutomaticPackageResolution','-jobs','2',
         'CODE_SIGN_STYLE=Manual','DEVELOPMENT_TEAM=B7N29972VM','CODE_SIGN_IDENTITY='+identity,
         'CURRENT_PROJECT_VERSION='+str(args.build_number),'ONLY_ACTIVE_ARCH=NO','archive'],'archive.log')
    app=archive_path/'Products/Applications/Siskin.app'
    run(['python3','-m','Tools.apple_build_validation','--app',app],'app-validation.log')
    run(['codesign','--verify','--deep','--strict',app],'app-codesign.log')
    run(['xcodebuild','-exportArchive','-archivePath',archive_path,'-exportOptionsPlist',
         Path(env['RUNNER_TEMP'])/'siskin-signing/ExportOptions.plist','-exportPath',output/'ipa'],'export.log')
    ipas=list((output/'ipa').glob('*.ipa'))
    if len(ipas)!=1:raise RuntimeError('Expected exactly one exported IPA')
    ipa=output/'Blabber.ipa';shutil.copy2(ipas[0],ipa)
    run(['python3','-m','Tools.apple_build_validation','--ipa',ipa],'ipa-validation.log')
    import plistlib
    info=plistlib.loads((app/'Info.plist').read_bytes())
    if info['CFBundleIdentifier']!='de.xmpp.blabber' or info['MinimumOSVersion']!='15.0':
        raise RuntimeError('Unexpected app identity or minimum iOS version')
    digest=hashlib.file_digest(ipa.open('rb'),'sha256').hexdigest()
    record=dict(sourceCommit=source,sourceDirty=False,buildHost='M1',architecture='arm64',
                xcode=capture(['xcodebuild','-version']).splitlines(),version=info['CFBundleShortVersionString'],
                build=info['CFBundleVersion'],minimumOS=info['MinimumOSVersion'],bundle=info['CFBundleIdentifier'],
                signer=identity,asset=ipa.name,sha256=digest)
    (output/'IPA-info.json').write_text(json.dumps(record,indent=2)+'\n')
    (output/'SHA256SUMS').write_text(digest+'  '+ipa.name+'\n')
    print(json.dumps(record),flush=True)


if __name__=='__main__':main()
