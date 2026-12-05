"""Expose failed Xcode log diagnostics in GitHub annotations."""
from pathlib import Path
import re
import sys

for name in sys.argv[1:]:
    path = Path(name)
    if path.exists():
        lines = path.read_text(errors='replace').splitlines()
        errors = [line for line in lines
                  if not re.match(r'\s*\d+\s*\|', line) and re.search(r'(?:^|\s)error:|Fatal error:|Precondition failed:|Assertion failed:|^FAIL:|TimeoutExpired|CalledProcessError', line)]
        if not errors and path.name == 'attachment-playback.log' and not any(line.startswith('PASS:') for line in lines):
            errors = [line for line in lines if line.strip()][-8:];
        for line in errors[-20:]:
            print('::error::' + line.replace('%','%25').replace('\r','%0D').replace('\n','%0A'))
