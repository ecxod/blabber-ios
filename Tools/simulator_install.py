"""Bounded recovery for simctl install timing out after a cold simulator boot."""
import hashlib
from pathlib import Path
import plistlib
import subprocess


def matching_install(source, installed):
    source, installed = Path(source), Path(installed)
    try:
        info = plistlib.loads((source / 'Info.plist').read_bytes())
        executable = info['CFBundleExecutable']
        files = [source / executable] + list(source.glob('*.sql')) + list(source.glob('*.m4a'))
        return all(hashlib.sha256(path.read_bytes()).digest() ==
                   hashlib.sha256((installed / path.relative_to(source)).read_bytes()).digest()
                   for path in files)
    except (OSError, KeyError, ValueError):
        return False


def install_test_app(identifier, app, bundle):
    """Retry one infrastructure timeout, never a compiler/test/signature failure."""
    command = ['xcrun', 'simctl', 'install', identifier, str(app)]
    for attempt in range(2):
        try:
            subprocess.run(command, check=True, timeout=180)
            return
        except subprocess.TimeoutExpired:
            print('Simulator installation timed out; checking installed bundle', flush=True)
            verified_path = None
            try:
                probe = subprocess.run(['xcrun', 'simctl', 'get_app_container', identifier, bundle, 'app'],
                                       check=True, capture_output=True, text=True, timeout=20)
                installed = probe.stdout.strip()
                if installed and matching_install(app, installed):
                    verified_path = installed
            except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
                pass
            if verified_path:
                # Signature errors are fatal; they must not enter the retry path.
                subprocess.run(['codesign', '--verify', '--deep', '--strict', verified_path], check=True, timeout=30)
                print('Current executable and test resources are installed and signature-verified', flush=True)
                return
            if attempt == 1:
                try:
                    log = subprocess.run(['xcrun', 'simctl', 'spawn', identifier, 'log', 'show', '--last', '1m',
                                          '--style', 'compact', '--predicate', 'process == "installd"'],
                                         capture_output=True, text=True, timeout=15)
                    print('Install-service diagnostic:', (log.stdout or '')[-8000:], (log.stderr or '')[-1000:], flush=True)
                except subprocess.TimeoutExpired:
                    print('Install-service diagnostic also timed out', flush=True)
                raise
            print('Restarting the migrated simulator once before repeating installation', flush=True)
            subprocess.run(['xcrun', 'simctl', 'shutdown', identifier], check=True, timeout=45)
            subprocess.run(['xcrun', 'simctl', 'boot', identifier], check=True, timeout=45)
            subprocess.run(['xcrun', 'simctl', 'bootstatus', identifier, '-b'], check=True, timeout=180)
    raise RuntimeError('Simulator installation did not complete')
