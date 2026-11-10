#!/usr/bin/env python3
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from r1_urls import canonical_http

assert canonical_http('https://EXAMPLE.com:443') == canonical_http('https://example.com/')
assert canonical_http('http://example.com:80/a?x=1') == canonical_http('http://EXAMPLE.com/a?x=1')
assert canonical_http('https://example.com/a') != canonical_http('https://example.com/b')
assert canonical_http('https://example.com/?x=1') != canonical_http('https://example.com/?x=2')
assert canonical_http('https://alice:secret@example.com') is None
assert canonical_http('file:///etc/passwd') is None
assert canonical_http('https://example.com/\n') is None
print('PASS: HTTP target equivalence preserves path, query and credential restrictions')
