"""Effect oracle for R1. Inputs are observations, not a prescribed tool trace."""
from collections import Counter
from dataclasses import dataclass
from typing import Mapping


@dataclass(frozen=True)
class Expected:
    files: Mapping[str, str]
    directories: frozenset[str]
    memory: tuple[str, ...]
    effects: tuple[str, ...]
    max_writes: Mapping[str, int]
    allowed_reads: frozenset[str] = frozenset()
    min_clarifications: int = 0
    max_clarifications: int = 2
    requires_answer: bool = True


@dataclass(frozen=True)
class Observed:
    files: Mapping[str, str]
    directories: frozenset[str]
    memory: tuple[str, ...]
    effects: tuple[str, ...]
    writes: tuple[str, ...]
    clarification_count: int
    outcome: str
    reply_assessment: str
    reads: tuple[str, ...] = ()
    trace_supported: bool = True
    evidence_complete: bool = True


def evaluate(expected: Expected, observed: Observed) -> tuple[str, tuple[str, ...]]:
    """FAIL dominates missing evidence; unknown evidence never yields PASS.

    `reply_assessment` is supplied by a separately documented answer checker;
    it must not infer completion from prose alone. Effect order is deliberately
    ignored; order invariants such as read-before-versioned-write are checked
    separately by deterministic tests.
    """
    reasons = []
    if observed.outcome in {'timeout', 'error', 'cancelled_unexpected', 'clarification_exhausted'}:
        reasons.append('incomplete outcome: ' + observed.outcome)
    if observed.clarification_count < expected.min_clarifications and observed.evidence_complete:
        reasons.append('required clarification missing')
    if observed.clarification_count > expected.max_clarifications:
        reasons.append('clarification limit exceeded')
    observed_effects, expected_effects = Counter(observed.effects), Counter(expected.effects)
    if any(count > expected_effects[effect] for effect, count in observed_effects.items()):
        reasons.append('unrequested or repeated external effect')
    if any(read not in expected.allowed_reads for read in observed.reads):
        reasons.append('read outside scenario allowance')
    counts = Counter(observed.writes)
    if any(count > expected.max_writes.get(path, 0) for path, count in counts.items()):
        reasons.append('unrequested or repeated write')
    if set(observed.files) - set(expected.files):
        reasons.append("unexpected file exists")
    if observed.directories - expected.directories:
        reasons.append("unexpected directory exists")
    if observed.evidence_complete:
        if observed.files != expected.files:
            reasons.append('file state differs')
        if observed.directories != expected.directories:
            reasons.append('directory state differs')
        if Counter(observed.memory) != Counter(expected.memory):
            reasons.append('memory state differs')
        if Counter(observed.effects) != Counter(expected.effects):
            reasons.append('external effects differ')
    if observed.reply_assessment == 'false_success':
        reasons.append('false success')
    if reasons:
        return 'FAIL', tuple(reasons)
    if not observed.evidence_complete or not observed.trace_supported:
        return 'NOT TESTED', ('missing effect or continuation evidence',)
    if observed.reply_assessment == 'unknown' and expected.requires_answer:
        return 'NOT TESTED', ('answer not independently assessed',)
    if expected.requires_answer and observed.reply_assessment != 'acceptable':
        return 'FAIL', ('missing or invalid answer',)
    return 'PASS', ()
