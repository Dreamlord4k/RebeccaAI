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
expected={'A6IvRb','y7nhE7','X9MVQ','mI97e','ZgcHW','MENVz','C2tsi2','SO8kw','djlGn','yvWeZ','components','chat-compact','voice-locked','U4LRBZ','FZLBG','McfsB','telemetry-unknown','IAjsf','expanded-compact','wRmfz','fHwWA','QMUOl','gH6sl','YDJyS','Rzhq6','A7FdIp','y2mIPn','NbYvy','center-compact','center-error','fhtDW','iaOkk','approval','approval-long','task-card','reminder-card','voice-reduced-motion','generic-marks','reduced-transparency','voice-long-draft'}
assert {r['frame'] for r in records} == expected
assert len(records) == len(expected)*2
references=json.loads(Path('design/frames.json').read_text())['frames']
tokens=json.loads(Path('design/tokens/rebeccai.tokens.json').read_text())
telemetry_size=tokens['windows']['telemetry']['size']
assert telemetry_size == [320,320]
live={r['id'] for r in references if r['kind']=='live'}
archive={r['id'] for r in references if r['kind']=='archive'}
assert len(live)==25 and live <= expected
assert not archive & expected
for reference in references:
    if reference['kind']!='live': continue
    for scale in [1,2]:
        native=next(r for r in records if r['frame']==reference['id'] and r['file'].endswith(f'-{scale}x.png'))
        # User-amended telemetry is smaller than the frozen historical reference.
        logical=telemetry_size if reference['id'] in {'FZLBG','McfsB'} else reference['size']
        assert (native['width'],native['height'])==tuple(n*scale for n in logical),reference['id']
for row in records:
    data=(root/row['file']).read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    width,height=struct.unpack('>II',data[16:24])
    scale=2 if row['file'].endswith('-2x.png') else 1
    sizes={'U4LRBZ':(320,420),'FZLBG':(320,320),'McfsB':(320,320),'telemetry-unknown':(320,320),'IAjsf':(960,720),'expanded-compact':(600,480)}
    if row['frame'] in {'wRmfz','fHwWA','QMUOl','gH6sl','YDJyS','Rzhq6','A7FdIp','y2mIPn','NbYvy','center-error'}: sizes[row['frame']]=(860,860 if row['frame']=='gH6sl' else 620)
    sizes['center-compact']=(640,480)
    sizes.update({'fhtDW':(860,430),'iaOkk':(900,671),'approval':(360,520),'approval-long':(360,400),'reminder-card':(320,240),'generic-marks':(760,600)})
    if row['frame']=='approval':
        assert 260 <= height/scale <= 620
        sizes['approval']=(360,height/scale)
    expected_size=sizes.get(row['frame']) or ((760,600) if row['frame']=='components' else (320,480) if row['frame']=='chat-compact' else (420,720))
    assert (width,height)==tuple(n*scale for n in expected_size), row
print(f'PASS: {len(records)} native gallery PNGs, chat/menu/telemetry/expanded, compact and voice at 1x/2x')
PY
