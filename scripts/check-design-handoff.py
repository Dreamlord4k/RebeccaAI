#!/usr/bin/env python3
"""Validate the frozen U10 handoff without launching the app or a model."""

import hashlib
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DESIGN = ROOT / "design"


def read_json(path):
    return json.loads(path.read_text())


def require(condition, message):
    if not condition:
        raise SystemExit(f"FAIL: {message}")


tokens = read_json(DESIGN / "tokens/rebeccai.tokens.json")
manifest = read_json(DESIGN / "frames.json")
require(tokens["meta"]["version"] == manifest["version"] == 8, "handoff version")
for name, path in tokens["meta"]["variables"]["map"].items():
    value = tokens
    for component in path.split("."):
        require(component in value, f"unresolved token {name}: {path}")
        value = value[component]

frames = manifest["frames"]
require(len(frames) == len({frame["id"] for frame in frames}) == 30, "30 unique frames")
require(sum(frame["kind"] == "archive" for frame in frames) == 5, "archive boundary")
expected = set()
for frame in frames:
    for scale in (1, 2):
        export = frame["exports"][f"{scale}x"]
        path = DESIGN / export["path"]
        expected.add(path)
        data = path.read_bytes()
        require(data[:8] == b"\x89PNG\r\n\x1a\n", f"PNG signature {path}")
        require(list(struct.unpack(">II", data[16:24])) == export["pixels"], f"PNG dimensions {path}")
        require(hashlib.sha256(data).hexdigest() == export["sha256"], f"PNG hash {path}")
        require(all(p >= logical * scale for p, logical in zip(export["pixels"], frame["size"])),
                f"export smaller than logical frame {path}")
    require(all(abs(a * 2 - b) <= 2 for a, b in zip(
        frame["exports"]["1x"]["pixels"], frame["exports"]["2x"]["pixels"])),
        f"export scale {frame['id']}")
require(set((DESIGN / "exports").rglob("*.png")) == expected, "unexpected/missing reference PNG")
by_id = {frame["id"]: frame for frame in frames}
for frame_id, size in {"A6IvRb": [420, 720], "IAjsf": [960, 720],
                       "U4LRBZ": [320, 420], "FZLBG": [320, 448],
                       "McfsB": [320, 448], "gH6sl": [860, 860]}.items():
    require(by_id[frame_id]["size"] == size, f"logical size {frame_id}")
require(tokens["windows"]["telemetry"]["size"] == [320, 448], "telemetry token")
for name in ("chat", "menu", "telemetry"):
    window = tokens["windows"][name]
    require(sum(row["h"] for row in window["rows"]) == window["size"][1], f"row sum {name}")
require(tokens["windows"]["expanded"]["rows"][1]["h"] == 686, "expanded columns")

fonts = read_json(DESIGN / "fonts.json")
for item in fonts["files"]:
    data = (ROOT / "resources/fonts" / item["file"]).read_bytes()
    require(len(data) == item["bytes"], f"font/license length {item['file']}")
    require(hashlib.sha256(data).hexdigest() == item["sha256"], f"font/license hash {item['file']}")
require(len(fonts["files"]) == 4, "two font files and two licenses")

mark = read_json(DESIGN / "tokens/mark-states.json")
require(set(mark["states"]) == {"idle", "thinking", "writing", "busy"}, "four mark states")
require(len({json.dumps(state) for state in mark["states"].values()}) == 4, "distinct mark states")
require(hashlib.sha256((ROOT / mark["referenceAsset"]).read_bytes()).hexdigest() == mark["sha256"], "mark source hash")
width, height = mark["coordinateSpace"]
for state in mark["states"].values():
    for operation in state["operations"]:
        x, y, w, h = operation["rect"]
        require(x >= 0 and y >= 0 and w > 0 and h > 0 and x + w <= width and y + h <= height,
                "mark operation outside source")
require("tokens/mark-states.json" in (DESIGN / "README.md").read_text(), "mark specification mapping")
audit = read_json(DESIGN / "layout-audit.json")
require(audit["liveFrames"] == 25 and audit["archivalFrames"] == 5, "layout audit scope")
require(audit["minimumTextSize"] >= 10, "live text below 10 pt")
require(not audit["reportedTextClipping"] and not audit["leftPlaceholderFrames"], "incomplete layout audit")
print("PASS: v8 token references; 30 frames / 60 PNGs; window rows; font/license hashes; 4 mark states")
