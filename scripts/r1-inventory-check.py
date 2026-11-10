#!/usr/bin/env python3
"""Verify that R1's effect inventory covers declared builtin tool risks."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parent.parent
inventory = (root / 'docs/tool-selection.md').read_text()
found = {}
for path in sorted((root / 'Sources/RebeccAICore/Tools').glob('*/*.swift')):
    source = path.read_text()
    if path.name != path.parent.name + '.swift' or not re.search(r'^// rebeccai-tool:\s+[A-Za-z_][A-Za-z_0-9]*\s*$', source, re.MULTILINE):
        continue
    name = re.search(r'\bname:\s*"([^"\n]+)"', source)
    risk = re.search(r'\brisk:\s*\.(read|write|shell)\b', source)
    if not name or not risk:
        raise SystemExit(f'Cannot inventory {path.relative_to(root)}')
    if name.group(1) in found:
        raise SystemExit(f'Duplicate tool: {name.group(1)}')
    found[name.group(1)] = risk.group(1)
missing = sorted(name for name, risk in found.items() if risk != 'read' and f'`{name}`' not in inventory)
if missing:
    print('Missing effectful tools:', ', '.join(missing), file=sys.stderr)
    sys.exit(1)
print(f"PASS: {len(found)} declared tools; {sum(value != 'read' for value in found.values())} effectful tools inventoried")
