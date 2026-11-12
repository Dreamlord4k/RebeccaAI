#!/usr/bin/env python3
"""Score A1 speech hypotheses against the fixed corpus lock.

WER is computed after the same normalize() used to build the lock. The first
clip is reported as the cold observation; the p95 gate excludes it. First
partial elapsed is measured from the start of the WAV, so it is a conservative
upper bound that includes the 0.25 s leading padding.

Usage:
  python3 scripts/voice-score.py --hypotheses .build/voice-corpus/hypotheses.json \
      --lock tests/fixtures/voice/manifest.lock.json [--gate] [--json-out FILE]
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCK = ROOT / "tests" / "fixtures" / "voice" / "manifest.lock.json"
CLEAN_WER_GATE = 0.15
FIRST_PARTIAL_GATE = 2.0


def load_normalizer():
    path = ROOT / "scripts" / "voice-corpus.py"
    spec = importlib.util.spec_from_file_location("voice_corpus", path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.normalize


normalize = load_normalizer()


def edit_distance(reference: list[str], hypothesis: list[str]) -> int:
    if not reference:
        return len(hypothesis)
    previous = list(range(len(hypothesis) + 1))
    for i, ref_word in enumerate(reference, start=1):
        current = [i] + [0] * len(hypothesis)
        for j, hyp_word in enumerate(hypothesis, start=1):
            substitution = 0 if ref_word == hyp_word else 1
            current[j] = min(
                previous[j] + 1,
                current[j - 1] + 1,
                previous[j - 1] + substitution,
            )
        previous = current
    return previous[-1]


def p95(values: list[float]) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    rank = max(1, math.ceil(0.95 * len(ordered)))
    return ordered[rank - 1]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--hypotheses", type=Path, required=True)
    parser.add_argument("--lock", type=Path, default=LOCK)
    parser.add_argument("--json-out", type=Path)
    parser.add_argument("--gate", action="store_true")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    lock = json.loads(args.lock.read_text(encoding="utf-8"))
    hypotheses_raw = json.loads(args.hypotheses.read_text(encoding="utf-8"))
    if isinstance(hypotheses_raw, dict):
        hypotheses_raw = hypotheses_raw.get("hypotheses", [])
    by_id = {item.get("id"): item for item in hypotheses_raw}

    rows = []
    for clip in lock["clips"]:
        item = by_id.get(clip["id"], {})
        reference = normalize(clip.get("expected_normalized", ""))
        final = item.get("final")
        hypothesis = normalize(final or "")
        ref_words = reference.split()
        hyp_words = hypothesis.split()
        tags = clip.get("tags", [])
        is_silence = not ref_words
        errors = edit_distance(ref_words, hyp_words) if not is_silence else 0
        wer = (errors / len(ref_words)) if ref_words else None
        error = item.get("error")
        if is_silence and error and "no speech detected" in error.lower():
            error = None  # expected for a silent clip; no text was produced
        rows.append({
            "id": clip["id"],
            "tags": tags,
            "reference": reference,
            "hypothesis": hypothesis,
            "raw_final": final,
            "wer": wer,
            "errors": errors,
            "reference_words": len(ref_words),
            "false_insertions": len(hyp_words) if is_silence else 0,
            "first_partial_seconds": item.get("firstPartialSeconds"),
            "final_seconds": item.get("finalSeconds"),
            "error": error,
            "silence": is_silence,
            "noisy": "noise" in tags,
        })

    missing = [clip["id"] for clip in lock["clips"] if clip["id"] not in by_id]
    errored = [row["id"] for row in rows if row["error"]]

    clean = [row for row in rows if not row["silence"] and not row["noisy"]]
    noisy = [row for row in rows if not row["silence"] and row["noisy"]]
    silence = [row for row in rows if row["silence"]]
    clean_errors = sum(row["errors"] for row in clean)
    clean_words = sum(row["reference_words"] for row in clean)
    noisy_errors = sum(row["errors"] for row in noisy)
    noisy_words = sum(row["reference_words"] for row in noisy)

    first_partials = [row["first_partial_seconds"] for row in rows
                      if row["first_partial_seconds"] is not None and not row["silence"]]
    warm_partials = first_partials[1:]
    cold = first_partials[0] if first_partials else None
    warm_p95 = p95(warm_partials)
    all_p95 = p95(first_partials)

    summary = {
        "clips": len(rows),
        "missing": missing,
        "errored": errored,
        "clean_wer": (clean_errors / clean_words) if clean_words else None,
        "clean_errors": clean_errors,
        "clean_reference_words": clean_words,
        "noisy_wer": (noisy_errors / noisy_words) if noisy_words else None,
        "noisy_errors": noisy_errors,
        "noisy_reference_words": noisy_words,
        "cold_first_partial_seconds": cold,
        "warm_p95_first_partial_seconds": warm_p95,
        "all_p95_first_partial_seconds": all_p95,
        "silence_false_insertions": sum(row["false_insertions"] for row in silence),
        "gate": {
            "clean_wer_max": CLEAN_WER_GATE,
            "first_partial_max_seconds": FIRST_PARTIAL_GATE,
            "passed": (
                not missing
                and not errored
                and bool(clean_words)
                and (clean_errors / clean_words) <= CLEAN_WER_GATE
                and warm_p95 is not None
                and warm_p95 <= FIRST_PARTIAL_GATE
                and sum(row["false_insertions"] for row in silence) == 0
            ),
        },
    }

    for row in rows:
        if args.verbose or row["error"]:
            print(f"{row['id']}: ref=“{row['reference']}” hyp=“{row['hypothesis']}” "
                  f"wer={row['wer']} error={row['error']}")
    print(f"clips: {summary['clips']} missing={missing} errored={errored}")
    print(f"clean WER: {summary['clean_wer']} ({clean_errors}/{clean_words})")
    print(f"noisy WER: {summary['noisy_wer']} ({noisy_errors}/{noisy_words})")
    print(f"cold first partial: {cold}")
    print(f"warm p95 first partial: {warm_p95} (all p95 {all_p95})")
    print(f"silence false insertions: {summary['silence_false_insertions']}")
    print(f"gate: {'PASS' if summary['gate']['passed'] else 'FAIL'} "
          f"(clean <= {CLEAN_WER_GATE:.0%}, warm p95 <= {FIRST_PARTIAL_GATE}s, "
          f"silence insertions = 0)")

    result = {"summary": summary, "rows": rows}
    if args.json_out:
        args.json_out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n",
                                 encoding="utf-8")
    if args.gate and not summary["gate"]["passed"]:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
