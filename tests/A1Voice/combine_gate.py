#!/usr/bin/env python3
"""Combine WER, latency and silence evidence into the A1 model gate.

voice-score.py scores text only; run_whisper_latency.py measures phrase-level
latency/RAM and the energy gate. This script is the single verdict used for
engine selection. It never edits the underlying artifacts.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--score", type=Path, required=True)
    parser.add_argument("--latency", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    score = json.loads(args.score.read_text(encoding="utf-8"))
    latency = json.loads(args.latency.read_text(encoding="utf-8"))
    summary = score["summary"]
    clean = summary["clean_wer_v2"]
    p95 = latency["warmP95FirstPartialSeconds"]
    silence = latency["silenceInsertions"]
    passed = (
        summary["missing"] == []
        and summary["errored"] == []
        and clean is not None and clean <= 0.15
        and p95 is not None and p95 <= 2.0
        and silence == 0
    )
    result = {
        "model": latency["model"],
        "sha256": latency["sha256"],
        "cleanWERv2": clean,
        "cleanWERv2Max": 0.15,
        "warmP95FirstPartialSeconds": p95,
        "warmP95MaxSeconds": 2.0,
        "silenceInsertions": silence,
        "missing": summary["missing"],
        "errored": summary["errored"],
        "passed": passed,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                        encoding="utf-8")
    print(f"{latency['model']}: {'PASS' if passed else 'FAIL'} "
          f"(WER v2 {clean:.2%}, p95 {p95:.3f}s, silence {silence})")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
