#!/usr/bin/env python3
"""Checks for exact_text normalization in the model comparison corpus."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('compare_models', ROOT / 'scripts/compare-models.py')
assert SPEC and SPEC.loader
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)

normalized = MODULE.normalized_exact
matches = MODULE.exact_text_matches

assert normalized('  «37».  ') == '37'
assert normalized('`391`') == '391'
assert normalized('КРАСНЫЙ-КИТ-742.') == 'КРАСНЫЙ-КИТ-742'

assert matches('37.', '37')
assert matches('391.', '391')
assert matches('КРАСНЫЙ-КИТ-742.', 'КРАСНЫЙ-КИТ-742')
assert matches('«37»', '37')
assert matches('(37)', '37')
assert matches('`37`', '37')
assert matches('37\n', '37')
assert matches('37,0', '37')
assert matches('37.0', '37')
assert matches('37!', '37')
assert matches('37?', '37')

assert not matches('ответ 37', '37')
assert not matches('37 рублей', '37')
assert not matches('38', '37')
assert not matches('', '37')
assert not matches('37-', '37')

print('exact_text checks: OK')
