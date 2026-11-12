#!/usr/bin/env python3
"""Run whisper.cpp over the fixed A1 corpus and checkpoint each answer.

This is a test harness, not app code. It uses the installed whisper-cli with
the same language/settings for every model. The output is hypotheses.json for
scripts/voice-score.py; no audio or transcripts are sent anywhere.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import resource
import subprocess
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCK = ROOT / "tests" / "fixtures" / "voice" / "manifest.lock.json"
AUDIO = ROOT / ".build" / "voice-corpus"
DEFAULT_OUT = ROOT / ".build" / "a1-whisper"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--name", required=True)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--lock", type=Path, default=LOCK)
    parser.add_argument("--audio-dir", type=Path, default=AUDIO)
    parser.add_argument("--clip")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    model = args.model.resolve()
    if not model.exists():
        raise SystemExit(f"model not found: {model}")
    lock = json.loads(args.lock.read_text(encoding="utf-8"))
    clips = lock["clips"]
    if args.clip:
        clips = [clip for clip in clips if clip["id"] == args.clip]
    if args.limit:
        clips = clips[:args.limit]
    if not clips:
        raise SystemExit("no clips selected")

    out_dir = (args.out / args.name).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    hypotheses_path = out_dir / "hypotheses.json"
    run_id = str(uuid.uuid4())
    started_at = datetime.now(timezone.utc).isoformat()
    rows = []
    if hypotheses_path.exists():
        existing = json.loads(hypotheses_path.read_text(encoding="utf-8"))
        if isinstance(existing, dict):
            rows = existing.get("hypotheses", [])
        else:
            rows = existing

    print(f"model: {model}")
    print(f"sha256: {sha256(model)}")
    print(f"runID: {run_id}; clips: {len(clips)}")
    for position, clip in enumerate(clips, 1):
        audio = args.audio_dir / clip["wav"]
        if not audio.exists():
            raise SystemExit(f"missing audio: {audio}")
        request_id = str(uuid.uuid4())
        command = [
            "whisper-cli",
            "-m", str(model),
            "-f", str(audio),
            "-l", "ru",
            "-nt",
            "-np",
        ]
        before = time.perf_counter()
        try:
            completed = subprocess.run(
                command, capture_output=True, text=True, timeout=args.timeout,
                check=False,
            )
            elapsed = time.perf_counter() - before
            final = completed.stdout.strip() or None
            error = None
            if completed.returncode != 0:
                error = f"exit {completed.returncode}: " + \
                    completed.stderr.strip().splitlines()[-1][:300]
            if completed.returncode == 0 and final is None and clip["text"]:
                error = "empty result for speech clip"
        except subprocess.TimeoutExpired:
            elapsed = time.perf_counter() - before
            final = None
            error = f"timeout after {args.timeout}s"
        rows.append({
            "id": clip["id"],
            "requestID": request_id,
            "final": final,
            "partials": [],
            "firstPartialSeconds": None,
            "finalSeconds": elapsed,
            "maxRSSBytes": None,
            "error": error,
        })
        printed = repr(final[:100]) if final else "<empty>"
        print(f"{position:02d} {clip['id']} {elapsed:.2f}s {printed}"
              + (f" error={error}" if error else ""))
        hypotheses_path.write_text(
            json.dumps(rows, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

    max_rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    meta = {
        "name": args.name,
        "model": str(model),
        "sha256": sha256(model),
        "runID": run_id,
        "startedAt": started_at,
        "finishedAt": datetime.now(timezone.utc).isoformat(),
        "clips": len(rows),
        "command": ["whisper-cli", "-m", str(model), "-f", "<clip>", "-l", "ru",
                    "-nt", "-np"],
        "maxRSSBytesChildren": max_rss,
        "hypotheses": str(hypotheses_path),
    }
    (out_dir / "meta.json").write_text(
        json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"max child RSS: {max_rss} bytes")
    print(f"hypotheses: {hypotheses_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
