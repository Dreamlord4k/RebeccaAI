#!/usr/bin/env python3
"""Score A1 speech hypotheses against the fixed corpus lock.

Three metrics are reported:
  v1 — word-level normalization (historical; numbers as words are penalized).
  v2 — the first entity-normalized metric (kept for historical comparison).
  v3 — entity-normalized with strict time context and currency symbols.

The gate uses v3, approved before this comparison: numbers are expected to be
digits, so formatting must not count as a recognition error, while duration
phrases such as "два дня" and symbols such as ₽/% stay meaningful.

The first clip is the cold observation; the p95 gate excludes it. First partial
elapsed is measured from the start of the WAV, so it is a conservative upper
bound that includes the 0.25 s leading padding.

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


def load_module(filename: str, module_name: str):
    path = ROOT / "scripts" / filename
    spec = importlib.util.spec_from_file_location(module_name, path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


normalize = load_module("voice-corpus.py", "voice_corpus").normalize
canonicalize_v2 = load_module("voice-entities-v2.py", "voice_entities_v2").canonicalize
canonicalize_v3 = load_module("voice-entities-v3.py", "voice_entities_v3").canonicalize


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


def metric_score(reference: str, hypothesis: str) -> dict:
    ref_words = reference.split()
    hyp_words = hypothesis.split()
    errors = edit_distance(ref_words, hyp_words)
    return {
        "reference": reference,
        "hypothesis": hypothesis,
        "errors": errors,
        "reference_words": len(ref_words),
        "wer": (errors / len(ref_words)) if ref_words else None,
        "false_insertions": len(hyp_words) if not ref_words else 0,
    }


def p95(values: list[float]) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    rank = max(1, math.ceil(0.95 * len(ordered)))
    return ordered[rank - 1]


def aggregate(rows: list[dict], metric: str) -> dict:
    clean = [row for row in rows if not row["silence"] and not row["noisy"]]
    noisy = [row for row in rows if not row["silence"] and row["noisy"]]
    silence = [row for row in rows if row["silence"]]
    clean_errors = sum(row[metric]["errors"] for row in clean)
    clean_words = sum(row[metric]["reference_words"] for row in clean)
    noisy_errors = sum(row[metric]["errors"] for row in noisy)
    noisy_words = sum(row[metric]["reference_words"] for row in noisy)
    return {
        f"clean_wer_{metric}": (clean_errors / clean_words) if clean_words else None,
        f"clean_errors_{metric}": clean_errors,
        f"clean_reference_words_{metric}": clean_words,
        f"noisy_wer_{metric}": (noisy_errors / noisy_words) if noisy_words else None,
        f"noisy_errors_{metric}": noisy_errors,
        f"noisy_reference_words_{metric}": noisy_words,
        f"silence_false_insertions_{metric}":
            sum(row[metric]["false_insertions"] for row in silence),
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--hypotheses", type=Path, required=True)
    parser.add_argument("--lock", type=Path, default=LOCK)
    parser.add_argument("--json-out", type=Path)
    parser.add_argument("--gate", action="store_true")
    parser.add_argument("--gate-metric", choices=("v1", "v2", "v3"), default="v3")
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
        expected = clip.get("expected_normalized", "")
        final = item.get("final")
        error = item.get("error")
        silence = not normalize(expected).split()
        if silence and error and "no speech detected" in error.lower():
            error = None  # expected for a silent clip; no text was produced
        v1 = metric_score(normalize(expected), normalize(final or ""))
        v2 = metric_score(canonicalize_v2(expected), canonicalize_v2(final or ""))
        v3 = metric_score(canonicalize_v3(expected), canonicalize_v3(final or ""))
        rows.append({
            "id": clip["id"],
            "tags": clip.get("tags", []),
            "raw_final": final,
            "first_partial_seconds": item.get("firstPartialSeconds"),
            "final_seconds": item.get("finalSeconds"),
            "error": error,
            "silence": silence,
            "noisy": "noise" in clip.get("tags", []),
            "v1": v1,
            "v2": v2,
            "v3": v3,
        })

    missing = [clip["id"] for clip in lock["clips"] if clip["id"] not in by_id]
    errored = [row["id"] for row in rows if row["error"]]

    first_partials = [row["first_partial_seconds"] for row in rows
                      if row["first_partial_seconds"] is not None and not row["silence"]]
    warm_partials = first_partials[1:]
    cold = first_partials[0] if first_partials else None
    warm_p95 = p95(warm_partials)
    all_p95 = p95(first_partials)

    gate_metric = args.gate_metric
    gates = {}
    for metric in ("v1", "v2", "v3"):
        values = aggregate(rows, metric)
        clean_wer = values[f"clean_wer_{metric}"]
        clean_words = values[f"clean_reference_words_{metric}"]
        gates[metric] = {
            "clean_wer_max": CLEAN_WER_GATE,
            "first_partial_max_seconds": FIRST_PARTIAL_GATE,
            "passed": (
                not missing
                and not errored
                and bool(clean_words)
                and clean_wer is not None
                and clean_wer <= CLEAN_WER_GATE
                and warm_p95 is not None
                and warm_p95 <= FIRST_PARTIAL_GATE
                and values[f"silence_false_insertions_{metric}"] == 0
            ),
        }

    v1_values = aggregate(rows, "v1")
    v2_values = aggregate(rows, "v2")
    v3_values = aggregate(rows, "v3")
    summary = {
        "clips": len(rows),
        "missing": missing,
        "errored": errored,
        "metric_gate": gate_metric,
        "clean_wer": v3_values["clean_wer_v3"],
        "clean_errors": v3_values["clean_errors_v3"],
        "clean_reference_words": v3_values["clean_reference_words_v3"],
        "noisy_wer": v3_values["noisy_wer_v3"],
        "noisy_errors": v3_values["noisy_errors_v3"],
        "noisy_reference_words": v3_values["noisy_reference_words_v3"],
        "cold_first_partial_seconds": cold,
        "warm_p95_first_partial_seconds": warm_p95,
        "all_p95_first_partial_seconds": all_p95,
        "silence_false_insertions": v3_values["silence_false_insertions_v3"],
        "gate": {
            "metric": gate_metric,
            "clean_wer_max": CLEAN_WER_GATE,
            "first_partial_max_seconds": FIRST_PARTIAL_GATE,
            "passed": gates[gate_metric]["passed"],
            "v1": gates["v1"],
            "v2": gates["v2"],
            "v3": gates["v3"],
        },
    }
    summary.update(v1_values)
    summary.update(v2_values)
    summary.update(v3_values)

    for row in rows:
        if args.verbose or row["error"]:
            print(f"{row['id']}: v1 {row['v1']['wer']} v2 {row['v2']['wer']} "
                  f"v3 {row['v3']['wer']} ref={row['v3']['reference']!r} "
                  f"hyp={row['v3']['hypothesis']!r} error={row['error']}")
    print(f"clips: {summary['clips']} missing={missing} errored={errored}")
    print(f"clean WER v1: {summary['clean_wer_v1']} "
          f"({summary['clean_errors_v1']}/{summary['clean_reference_words_v1']})")
    print(f"clean WER v2: {summary['clean_wer_v2']} "
          f"({summary['clean_errors_v2']}/{summary['clean_reference_words_v2']})")
    print(f"clean WER v3: {summary['clean_wer_v3']} "
          f"({summary['clean_errors_v3']}/{summary['clean_reference_words_v3']})")
    print(f"noisy WER v1: {summary['noisy_wer_v1']} | "
          f"v2: {summary['noisy_wer_v2']} | v3: {summary['noisy_wer_v3']}")
    print(f"cold first partial: {cold}")
    print(f"warm p95 first partial: {warm_p95} (all p95 {all_p95})")
    print(f"silence false insertions: v1 "
          f"{summary['silence_false_insertions_v1']} | v2 "
          f"{summary['silence_false_insertions_v2']} | v3 "
          f"{summary['silence_false_insertions_v3']}")
    print(f"gate ({gate_metric}): "
          f"{'PASS' if summary['gate']['passed'] else 'FAIL'} "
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
