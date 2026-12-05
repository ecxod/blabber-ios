"""Expose failed Xcode log diagnostics in GitHub annotations."""
from pathlib import Path
import re
import sys

for name in sys.argv[1:]:
    path = Path(name)
    if path.exists():
        errors = [line for line in path.read_text(errors='replace').splitlines()
                  if re.search(r'(?:^|\s)error:|Fatal error:|Precondition failed:|Assertion failed:', line)]
        for line in errors[-20:]:
            print('::error::' + line.replace('%','%25').replace('\r','%0D').replace('\n','%0A'))
