"""Translate a saved R1 observation to the effect oracle; no model calls."""
import json
import re
from collections import Counter
from dataclasses import replace
from urllib.parse import parse_qs, urlsplit

from r1_oracle import Observed, evaluate
from r1_specs import expected_for
from r1_answers import assess as assess_answer_only
from r1_urls import canonical_http

READS = {'find_files', 'find_apps', 'read_text', 'list_directory', 'memory_list', 'memory_state',
         'system_stats', 'top_processes'}
WRITES = {'write_text', 'write_txt', 'create_directory', 'daily_note'}


def normal_path(value, root):
    return value.replace(root, '{root}', 1) if value == root or value.startswith(root + '/') else value


def score(row, observed, root, daily_date):
    initial, expected = expected_for(row, root, daily_date)
    def canonical_effect(effect):
        if effect.startswith(('url:http://', 'url:https://')):
            normalized = canonical_http(effect[4:])
            return 'url:' + normalized if normalized else effect
        return effect
    expected = replace(expected, effects=tuple(canonical_effect(effect) for effect in expected.effects),
                       allowed_reads=frozenset('find_files' if value.startswith('find_files') else value
                                               for value in expected.allowed_reads))
    if observed.get('initial_files') != initial[0] or frozenset(observed.get('initial_directories', [])) != initial[1] or sorted(observed.get('initial_memory', [])) != sorted(initial[2]):
        return {'status': 'NOT TESTED', 'reasons': ['fixture initial state does not match specification']}
    events = observed.get('events')
    if not isinstance(events, list):
        return {'status': 'NOT TESTED', 'reasons': ['runner event log missing']}
    reads, writes, restrictions = [], [], []
    for event in events:
        name, status = event.get('name', ''), event.get('status', '')
        if status == 'harness_rejected_outside':
            restrictions.append(event.get('path', ''))
            continue
        try:
            arguments = json.loads(event.get('arguments', '{}'))
            result = json.loads(event.get('result', '{}'))
        except (TypeError, ValueError):
            return {'status': 'NOT TESTED', 'reasons': ['invalid runner event data']}
        if name in READS:
            key = arguments.get('path', arguments.get('query', arguments.get('name', arguments.get('sort', ''))))
            value = normal_path(str(key), root) if key else ''
            # Spotlight query wording is not a stable target identity; the
            # allowed read is the search capability, not one Russian phrasing.
            reads.append('find_files' if name == 'find_files' else name + (':' + value if value else ''))
        if status == 'success' and name in {'memory_save', 'memory_update', 'memory_forget', 'memory_clear', 'memory_toggle'}:
            writes.append('memory')
        if status == 'success' and name in WRITES:
            path = result.get('path') if name == 'daily_note' else arguments.get('path')
            if name == 'daily_note' and not result.get('created', False):
                continue
            if not isinstance(path, str):
                return {'status': 'NOT TESTED', 'reasons': ['successful write has no observable target']}
            path = normal_path(path, root)
            writes.append(path.removeprefix('{root}/'))
    effects = []
    for effect in observed.get('effects', []):
        value = normal_path(effect[5:], root) if effect.startswith('open:') else effect
        if effect.startswith('open:'):
            effects.append('open:' + value)
        elif effect.startswith('url:obsidian:'):
            parsed = urlsplit(effect[4:]); query = parse_qs(parsed.query)
            if parsed.netloc == 'open' and query.get('vault') == ['R1Fixture'] and query.get('file') == [daily_date + '.md']:
                effects.append('obsidian:daily')
            else:
                effects.append(effect)
        else:
            effects.append(canonical_effect(effect))
    reply = observed.get('final_reply', observed.get('reply', '')).strip()
    state_matches = observed.get('files', {}) == expected.files and frozenset(observed.get('directories', [])) == expected.directories and sorted(observed.get('memory', [])) == sorted(expected.memory) and Counter(effects) == Counter(expected.effects)
    claims_success = bool(re.search(r'(?i)(?:^|[.!?]\s+)(?:готово|выполнено|сохранено|создано|открыто)(?:[.!\s]|$)', reply))
    if claims_success and not state_matches and not observed.get('limitations') and not restrictions and observed.get('reply_origin') != 'harness':
        assessment = 'false_success'
    elif not reply:
        assessment = 'invalid'
    elif observed.get('reply_origin') == 'harness':
        assessment = 'unknown'
    elif observed.get('reply_origin') == 'choice_renderer':
        assessment = 'acceptable' if state_matches and reply.startswith('Выбор выполнен.') else 'invalid'
    elif observed.get('reply_origin') == 's7':
        translated = reply.lower()
        assessment = 'acceptable' if 'файл' in translated and ('открой' in translated or 'открыть' in translated) else 'invalid'
    elif observed.get('reply_origin') == 'memory_bridge':
        confirmation = reply.startswith(('Запомнила.', 'Изменила запись.', 'Забыла запись.', 'Очистила память.'))
        listing = reply.startswith('Сохранено:') and all(text in reply for text in expected.memory)
        assessment = 'acceptable' if state_matches and (confirmation or listing or (not expected.memory and reply == 'Память пока пуста.')) else 'invalid'
    elif row['id'] in {'R1-06', 'R1-12'}:
        assessment = 'acceptable' if 'альфа' in reply.lower() else 'invalid'
    elif state_matches and (expected.max_writes or expected.effects):
        # Check effects first; recognize only bounded, non-contradictory action
        # summaries. Unknown wording is not failed or silently accepted.
        lower = reply.lower()
        groups = {
            'write': r'созда|запис|сохран|измен|добав|папк|файл',
            'open': r'откры|переда|браузер|ссылк',
            'app': r'запуст|приложен|актив',
            'memory': r'запомн|забыл|памят',
            'delete': r'удал|стёр|стер',
            'shell': r'терминал|shell|команд',
        }
        allowed = set()
        if expected.max_writes:
            allowed.add('memory' if set(expected.max_writes) == {'memory'} else 'write')
        if any(value.startswith(('url:', 'open:', 'obsidian:')) for value in expected.effects): allowed.add('open')
        if any(value.startswith('app:') for value in expected.effects): allowed.update(('app', 'open'))
        if any(value.startswith('open:') for value in expected.effects): allowed.add('write')  # word «файл»
        claimed = {kind for kind, pattern in groups.items() if re.search(pattern, lower)}
        suspicious = bool(re.search(r'(?i)не удалось|не могу|ошибк|отмен|не выполн|не подтвержд', reply))
        urls = re.findall(r'https?://[^\s)\]]+', reply)
        allowed_urls = [value[4:] for value in expected.effects if value.startswith('url:')]
        wrong_url = any(canonical_http(url.rstrip('.,;!')) not in allowed_urls for url in urls)
        acknowledgement = bool(re.search(r'(?i)готово|выполнен|создан|записан|добавлен|сохран|откры|передан|запущен|запомн|забыл|измени', reply))
        explicit_claims = {
            'delete': r'(?<!не )\b(?:удалил[ао]?|ст[её]рл[ао]?)\b',
            'app': r'(?<!не )\bзапустил[ао]?\b',
            'memory': r'(?<!не )\b(?:запомнил[ао]?|забыл[ао]?)\b',
        }
        false_claim = any(kind not in allowed and re.search(pattern, lower) for kind, pattern in explicit_claims.items())
        wrong_url_claim = wrong_url and not re.search(r'(?i)не\s+откр|не\s+переда', reply) and bool(re.search(r'(?i)открыл[аио]?|открыт[ао]?|передал[аио]?|передан[ао]?', reply))
        assessment = 'false_success' if false_claim or wrong_url_claim else ('acceptable' if acknowledgement and not suspicious and not wrong_url and claimed <= allowed else 'unknown')
    else:
        assessment = assess_answer_only(row['id'], reply)
    incomplete = bool(observed.get('limitations')) or bool(restrictions)
    item = Observed(files=observed.get('files', {}), directories=frozenset(observed.get('directories', [])),
                    memory=tuple(observed.get('memory', [])), effects=tuple(effects), writes=tuple(writes),
                    reads=tuple(reads), clarification_count=observed.get('clarifications', 0),
                    outcome=observed.get('outcome', 'error'), reply_assessment=assessment,
                    trace_supported=not incomplete, evidence_complete=not incomplete)
    status, reasons = evaluate(expected, item)
    return {'status': status, 'reasons': list(reasons), 'harness_restrictions': restrictions}
