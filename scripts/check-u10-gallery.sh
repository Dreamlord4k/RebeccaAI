#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
OUTPUT="$ROOT/.build/u10/native-current"
REBECCAI_GALLERY_DIR="$ROOT/.build/u10/gallery-state" \
  "$ROOT/.build/RebeccAI.app/Contents/MacOS/RebeccAI" --ui-gallery --redesign --snapshot-dir "$OUTPUT"
python3 - "$OUTPUT" <<'PY'
import json, struct, sys
from pathlib import Path
root=Path(sys.argv[1]); records=json.loads((root/'manifest.json').read_text())
expected={'A6IvRb','y7nhE7','X9MVQ','mI97e','ZgcHW','MENVz','C2tsi2','SO8kw','djlGn','yvWeZ','components','chat-compact','voice-locked'}
assert {r['frame'] for r in records} == expected
assert len(records) == len(expected)*2
for row in records:
    data=(root/row['file']).read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    width,height=struct.unpack('>II',data[16:24])
    scale=2 if row['file'].endswith('-2x.png') else 1
    expected_size=(760,600) if row['frame']=='components' else (320,480) if row['frame']=='chat-compact' else (420,720)
    assert (width,height)==tuple(n*scale for n in expected_size), row
print(f'PASS: {len(records)} native gallery PNGs, all chat states, compact and locked voice at 1x/2x')
PY
