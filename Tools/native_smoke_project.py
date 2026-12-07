"""Generate a small standard Xcode app around the production native smoke sources.

Xcode supplies the simulator bundle metadata and Swift runtime embedding that a
bare swiftc executable lacks. This does not compile another copy of Blabber.
"""
import hashlib
import json
from pathlib import Path


def _pbx(value):
    if isinstance(value, dict):
        return '{\n' + '\n'.join(_pbx(str(k)) + ' = ' + _pbx(v) + ';' for k, v in value.items()) + '\n}'
    if isinstance(value, list):
        return '(' + ','.join(_pbx(v) for v in value) + ')'
    if isinstance(value, int):
        return str(value)
    return json.dumps(str(value))


def create_project(output, sources, audio, library, headers, info, entitlements, resources=(), frameworks=()):
    output = Path(output)
    objects = {}
    def add(identifier, **fields):
        key = hashlib.sha256(identifier.encode()).hexdigest()[:24].upper()
        objects[key] = fields
        return key
    source_files = []
    source_builds = []
    for path in sources:
        path = Path(path).resolve()
        ref = add(str(path), isa='PBXFileReference', lastKnownFileType='sourcecode.swift', path=str(path), sourceTree='<absolute>')
        source_files.append(ref)
        source_builds.append(add(str(path) + ':build', isa='PBXBuildFile', fileRef=ref))
    audio_ref = add('audio', isa='PBXFileReference', lastKnownFileType='audio.aac', name='audio.m4a', path=str(Path(audio).resolve()), sourceTree='<absolute>')
    audio_build = add('audio:build', isa='PBXBuildFile', fileRef=audio_ref)
    resource_refs = [audio_ref]
    resource_builds = [audio_build]
    for path in resources:
        path = Path(path).resolve()
        ref = add(str(path), isa='PBXFileReference', lastKnownFileType='text', path=str(path), sourceTree='<absolute>')
        resource_refs.append(ref)
        resource_builds.append(add(str(path) + ':resource-build', isa='PBXBuildFile', fileRef=ref))
    library_ref = add('go-library', isa='PBXFileReference', lastKnownFileType='archive.ar', path=str(Path(library).resolve()), sourceTree='<absolute>')
    library_build = add('go-library:build', isa='PBXBuildFile', fileRef=library_ref)
    framework_refs, framework_builds, embedded_builds = [], [], []
    for path in frameworks:
        path = Path(path).resolve()
        ref = add(str(path), isa='PBXFileReference', lastKnownFileType='wrapper.framework', path=str(path), sourceTree='<absolute>')
        framework_refs.append(ref)
        framework_builds.append(add(str(path) + ':framework-build', isa='PBXBuildFile', fileRef=ref))
        embedded_builds.append(add(str(path) + ':embed-build', isa='PBXBuildFile', fileRef=ref,
                                   settings={'ATTRIBUTES': ['CodeSignOnCopy', 'RemoveHeadersOnCopy']}))
    product = add('app', isa='PBXFileReference', explicitFileType='wrapper.application', path='AttachmentPlaybackSmoke.app', sourceTree='BUILT_PRODUCTS_DIR')
    products = add('products', isa='PBXGroup', children=[product], name='Products', sourceTree='<group>')
    group = add('root-group', isa='PBXGroup', children=source_files + resource_refs + framework_refs + [library_ref, products], sourceTree='<group>')
    source_phase = add('sources', isa='PBXSourcesBuildPhase', buildActionMask=2147483647, files=source_builds, runOnlyForDeploymentPostprocessing=0)
    resource_phase = add('resources', isa='PBXResourcesBuildPhase', buildActionMask=2147483647, files=resource_builds, runOnlyForDeploymentPostprocessing=0)
    framework_phase = add('frameworks', isa='PBXFrameworksBuildPhase', buildActionMask=2147483647, files=[library_build] + framework_builds, runOnlyForDeploymentPostprocessing=0)
    embed_phase = add('embed-frameworks', isa='PBXCopyFilesBuildPhase', buildActionMask=2147483647,
                      dstPath='', dstSubfolderSpec=10, files=embedded_builds, name='Embed Frameworks', runOnlyForDeploymentPostprocessing=0) if embedded_builds else None
    settings = {
        'PRODUCT_NAME': 'AttachmentPlaybackSmoke', 'PRODUCT_BUNDLE_IDENTIFIER': 'de.xmpp.blabber.attachment-smoke',
        'SWIFT_VERSION': '5.0', 'SWIFT_OPTIMIZATION_LEVEL': '-Onone', 'SDKROOT': 'iphoneos',
        'SUPPORTED_PLATFORMS': 'iphonesimulator', 'IPHONEOS_DEPLOYMENT_TARGET': '13.0',
        'TARGETED_DEVICE_FAMILY': '1', 'CLANG_ENABLE_MODULES': 'YES', 'CLANG_ENABLE_OBJC_ARC': 'YES',
        'INFOPLIST_FILE': str(Path(info).resolve()), 'CODE_SIGN_ENTITLEMENTS': str(Path(entitlements).resolve()),
        'DEVELOPMENT_TEAM': 'B7N29972VM', 'CODE_SIGN_STYLE': 'Manual',
        'SWIFT_INCLUDE_PATHS': [str(Path(headers).resolve())],
        'HEADER_SEARCH_PATHS': [str(Path(headers).resolve())],
        'ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES': 'YES',
        'LD_RUNPATH_SEARCH_PATHS': ['$(inherited)', '@executable_path/Frameworks', '/usr/lib/swift'],
        'OTHER_LDFLAGS': ['$(inherited)', '-framework', 'CoreFoundation', '-framework', 'Security', '-lresolv', '-lsqlite3'],
    }
    if frameworks:
        settings['FRAMEWORK_SEARCH_PATHS'] = ['$(inherited)'] + [str(Path(p).resolve().parent) for p in frameworks]
    config = add('debug-config', isa='XCBuildConfiguration', buildSettings=settings, name='Debug')
    config_list = add('configs', isa='XCConfigurationList', buildConfigurations=[config], defaultConfigurationIsVisible=0, defaultConfigurationName='Debug')
    target = add('target', isa='PBXNativeTarget', buildConfigurationList=config_list,
                 buildPhases=[source_phase, framework_phase, resource_phase] + ([embed_phase] if embed_phase else []), buildRules=[], dependencies=[],
                 name='AttachmentPlaybackSmoke', productName='AttachmentPlaybackSmoke', productReference=product,
                 productType='com.apple.product-type.application')
    project_config = add('project-config', isa='XCBuildConfiguration', buildSettings={}, name='Debug')
    project_configs = add('project-configs', isa='XCConfigurationList', buildConfigurations=[project_config], defaultConfigurationIsVisible=0, defaultConfigurationName='Debug')
    project = add('project', isa='PBXProject', attributes={'LastUpgradeCheck': '2630'},
                  buildConfigurationList=project_configs, compatibilityVersion='Xcode 14.0', developmentRegion='en',
                  hasScannedForEncodings=0, knownRegions=['en'], mainGroup=group, productRefGroup=products,
                  projectDirPath='', projectRoot='', targets=[target])
    folder = output / 'NativeChecks.xcodeproj'
    folder.mkdir(parents=True, exist_ok=True)
    (folder / 'project.pbxproj').write_text('// !$*UTF8*$!\n' + _pbx({'archiveVersion': 1, 'classes': {}, 'objectVersion': 56, 'objects': objects, 'rootObject': project}))
    scheme = folder / 'xcshareddata/xcschemes/AttachmentPlaybackSmoke.xcscheme'
    scheme.parent.mkdir(parents=True, exist_ok=True)
    scheme.write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2630" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="AttachmentPlaybackSmoke.app" BlueprintName="AttachmentPlaybackSmoke" ReferencedContainer="container:NativeChecks.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction></Scheme>''')
    return folder
