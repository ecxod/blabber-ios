"""Verify release telemetry is disabled without linking any telemetry SDK."""
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
binary = Path(os.environ['RUNNER_TEMP']) / 'call-diagnostic-tests'
subprocess.run([
    'swiftc', '-swift-version', '5',
    str(root / 'SiskinIM/diagnostics/CallCandidateBuffer.swift'),
    str(root / 'SiskinIM/diagnostics/CallDiagnosticTrace.swift'),
    str(root / 'SiskinIM/diagnostics/CallDiagnosticPolicy.swift'),
    str(root / 'SiskinIM/diagnostics/CallDiagnostics.swift'),
    str(root / 'Tests/CallDiagnosticsTests.swift'), '-o', str(binary),
], check=True, timeout=180)
subprocess.run([str(binary)], check=True, timeout=30)
