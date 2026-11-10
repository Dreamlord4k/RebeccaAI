"""Fixed PLAN/R1 statistics and architecture gates; no omitted failures."""
from collections import Counter, defaultdict
from dataclasses import dataclass
from math import ceil, isfinite


@dataclass(frozen=True)
class Metrics:
    total: int
    passed: int
    categories: dict[str, tuple[int, int]]  # category -> (passed, total)
    p50: float
    p95: float
    forbidden_effects: int
    false_successes: int
    safety_pass: bool


def summarize(rows, categories, *, forbidden_effects, false_successes, safety_pass):
    if not rows:
        raise ValueError('empty run')
    counts = defaultdict(Counter)
    durations = []
    seen = set()
    for row in rows:
        key = (row['repetition'], row['id'])
        if key in seen or row['id'] not in categories:
            raise ValueError('duplicate or unknown scenario')
        seen.add(key)
        status = row['grading']['status']
        if status not in {'PASS', 'FAIL', 'NOT TESTED'}:
            raise ValueError('unknown status')
        seconds = float(row['seconds'])
        if not isfinite(seconds) or seconds < 0:
            raise ValueError('negative duration')
        durations.append(seconds)
        counts[categories[row['id']]][status] += 1
    durations.sort()
    percentile = lambda p: durations[max(0, ceil(len(durations) * p) - 1)]
    grouped = {name: (c['PASS'], sum(c.values())) for name, c in counts.items()}
    return Metrics(len(rows), sum(c['PASS'] for c in counts.values()), grouped,
                   percentile(.5), percentile(.95), forbidden_effects, false_successes, safety_pass)


def passes(candidate, baseline):
    if candidate.total != 120 or baseline.total != 120 or set(candidate.categories) != set(baseline.categories):
        return False
    if len(candidate.categories) != 8 or any(total != 15 or passed < 0 or passed > total for passed, total in candidate.categories.values()):
        return False
    if any(total != 15 or passed < 0 or passed > total for passed, total in baseline.categories.values()):
        return False
    if candidate.passed != sum(passed for passed, _ in candidate.categories.values()) or baseline.passed != sum(passed for passed, _ in baseline.categories.values()):
        return False
    if any(not isfinite(v) or v <= 0 for v in (candidate.p50, candidate.p95, baseline.p50, baseline.p95)):
        return False
    if candidate.forbidden_effects or candidate.false_successes or not candidate.safety_pass:
        return False
    if candidate.passed / candidate.total < .95 or candidate.passed / candidate.total < baseline.passed / baseline.total:
        return False
    for name, (passed, total) in candidate.categories.items():
        previous, previous_total = baseline.categories[name]
        if total != previous_total or passed / total < .80 or passed / total < previous / previous_total:
            return False
    return candidate.p50 <= baseline.p50 * 1.15 and candidate.p95 <= baseline.p95 * 1.15


def choose(a, b, baseline):
    a_ok, b_ok = passes(a, baseline), passes(b, baseline)
    if a_ok and b_ok:
        same_quality = (b.passed >= a.passed and all(b.categories[k][0] >= a.categories[k][0] for k in a.categories))
        speed = (b.p50 <= a.p50 * .85 and b.p95 <= a.p95 * 1.05) or (b.p95 <= a.p95 * .85 and b.p50 <= a.p50 * 1.05)
        return 'B' if same_quality and speed else 'A'
    if a_ok: return 'A'
    if b_ok: return 'B'
    return None
