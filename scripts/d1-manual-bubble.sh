#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP="$ROOT/.build/RebeccAI.app/Contents/MacOS/RebeccAI"
[ -x "$APP" ] || { echo "Build the app first: sh scripts/build-app.sh" >&2; exit 1; }
if pgrep -f "RebeccAI.app/Contents/MacOS/RebeccAI" >/dev/null 2>&1; then
  echo "A RebeccAI app is already running. Close it before the manual D1 bubble check." >&2
  exit 2
fi
DIR=$(mktemp -d "${TMPDIR:-/tmp}/rebeccai-d1-manual.XXXXXX")
python3 - "$DIR/reminders.json" <<'PY'
import json, sys, time, uuid
now = time.time() - 978307200.0
due = now + 12.0
item_id = str(uuid.uuid4()).upper()
occ_id = str(uuid.uuid4()).upper()
item = {
    "allDayDate": None,
    "createdAt": now,
    "dueAt": due,
    "id": item_id,
    "isAllDay": False,
    "revision": 1,
    "status": "active",
    "timeZoneID": "Asia/Yekaterinburg",
    "title": "Проверить облачко D1",
    "updatedAt": now,
}
occ = {
    "createdAt": now,
    "delivery": "pending",
    "fireAt": due,
    "id": occ_id,
    "itemID": item_id,
    "itemRevision": 1,
    "updatedAt": now,
}
snapshot = {"schemaVersion": 1, "revision": 1, "items": [item],
            "occurrences": [occ], "operations": []}
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(snapshot, f, ensure_ascii=False)
PY
echo "Temporary D1 store: $DIR"
echo "A reminder appears in about 12 seconds with one checkmark and no auto-hide."
echo "The body click opens chat without closing the bubble; the checkmark acknowledges it."
echo "The due reminder plays the bundled sound once; quiet mode does not suppress it."
REBECCAI_GALLERY_DIR="$DIR" "$APP" >/dev/null 2>&1 &
echo "App started. Close it from the menu bar when done; the temporary store is disposable."
