#!/usr/bin/env python3
"""Verify that every review finding is mapped to an existing U7 task exactly once."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REVIEW_MAP = ROOT / "docs" / "u7-review-map.md"
TASKS = ROOT / "TASKS.md"

EXPECTED = {"P0": 12, "P1": 16, "P2": 48, "P3": 16}
TASK_PATTERN = re.compile(r"U7\.[12]\.\d{2}")


def table_ids(text: str) -> list[str]:
    ids: list[str] = []
    for line in text.splitlines():
        match = re.match(r"\|\s*(P[0-3]-\d{1,2})\s*\|", line)
        if match:
            ids.append(match.group(1))
    return ids


def main() -> int:
    review_map = REVIEW_MAP.read_text(encoding="utf-8")
    tasks = TASKS.read_text(encoding="utf-8")
    ids = table_ids(review_map)
    problems: list[str] = []

    for prefix, expected in EXPECTED.items():
        actual = sum(1 for item in ids if item.startswith(prefix + "-"))
        if actual != expected:
            problems.append(f"{prefix}: expected {expected} rows, found {actual}")

    duplicates = sorted({item for item in ids if ids.count(item) > 1})
    if duplicates:
        problems.append("duplicate IDs: " + ", ".join(duplicates))

    known_tasks = set(TASK_PATTERN.findall(tasks))
    for line in review_map.splitlines():
        match = re.match(r"\|\s*(P[0-3]-\d{1,2})\s*\|([^|]*)\|", line)
        if not match:
            continue
        row_id, cells = match.groups()
        referenced = set(TASK_PATTERN.findall(cells))
        if not referenced:
            problems.append(f"{row_id}: no task reference")
        missing = sorted(referenced - known_tasks)
        if missing:
            problems.append(f"{row_id}: unknown task(s) {', '.join(missing)}")

    if len(ids) != sum(EXPECTED.values()):
        problems.append(f"total: expected {sum(EXPECTED.values())}, found {len(ids)}")

    if "Baseline U7.1.01" not in review_map:
        problems.append("missing Baseline U7.1.01 evidence section")

    if problems:
        print("FAIL: review map coverage")
        for problem in problems:
            print(" -", problem)
        return 1

    print(
        "PASS: 92 review IDs mapped once "
        "(P0=12, P1=16, P2=48, P3=16), every task exists in TASKS.md"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
