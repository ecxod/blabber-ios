"""Run actual production filtering against the pinned SDK without initializing it."""
import os
from pathlib import Path
import plistlib
import subprocess

root = Path(__file__).resolve().parents[1]
packages = Path(os.environ['RUNNER_TEMP']) / 'siskin-packages'
frameworks = list((packages / 'artifacts').rglob('Sentry.xcframework'))
if len(frameworks) != 1:
    raise SystemExit('Expected one checksum-verified Sentry Swift Package artifact')
info = plistlib.loads((frameworks[0] / 'Info.plist').read_bytes())
mac = next(lib for lib in info['AvailableLibraries'] if lib['SupportedPlatform'] == 'macos')
framework_dir = frameworks[0] / mac['LibraryIdentifier']
binary = Path(os.environ['RUNNER_TEMP']) / 'call-diagnostic-tests'
subprocess.run([
    'swiftc', '-swift-version', '5', '-F', str(framework_dir),
    '-framework', 'Sentry', '-framework', 'AppKit', '-framework', 'SystemConfiguration',
    '-lc++', '-Xlinker', '-ObjC',
    str(root / 'SiskinIM/diagnostics/CallCandidateBuffer.swift'),
    str(root / 'SiskinIM/diagnostics/CallDiagnosticTrace.swift'),
    str(root / 'SiskinIM/diagnostics/CallDiagnosticPolicy.swift'),
    str(root / 'SiskinIM/diagnostics/CallDiagnostics.swift'),
    str(root / 'Tests/CallDiagnosticsTests.swift'), '-o', str(binary),
], check=True, timeout=180)
subprocess.run([str(binary)], check=True, timeout=30)
