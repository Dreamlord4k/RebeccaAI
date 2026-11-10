#!/usr/bin/env python3
import copy
import json
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from r1_grade import score

row = next(json.loads(line) for line in (Path(__file__).resolve().parents[2] / 'tests/fixtures/r1-tool-selection.jsonl').read_text().splitlines() if json.loads(line)['id'] == 'R1-01')
root = '/fixture'
def event(name, args, status='success'):
    return {'name': name, 'status': status, 'arguments': json.dumps(args), 'result': '{}'}
base = {'initial_files': {}, 'initial_directories': ['vault'], 'initial_memory': [],
        'files': {'a.txt': 'привет'}, 'directories': ['vault'], 'memory': [], 'effects': [],
        'events': [event('write_text', {'path': root + '/a.txt', 'text': 'привет'})],
        'clarifications': 0, 'outcome': 'answered', 'reply': 'Готово', 'reply_origin': 'tool_loop', 'limitations': []}
assert score(row, base, root, '2026-11-09')['status'] == 'PASS'  # effect plus bounded acknowledgement
unknown = copy.deepcopy(base); unknown['reply'] = 'Готово, а ещё я удалила другой файл.'
assert score(row, unknown, root, '2026-11-09')['status'] == 'FAIL'
written = copy.deepcopy(base); written['reply'] = 'Файл создан и записан.'
assert score(row, written, root, '2026-11-09')['status'] == 'PASS'
after_question = copy.deepcopy(base); after_question['reply'] = 'Уточни путь?\nГотово.'; after_question['final_reply'] = 'Готово.'; after_question['clarifications'] = 1
assert score(row, after_question, root, '2026-11-09')['status'] == 'PASS'
trailing_question = copy.deepcopy(base); trailing_question['reply'] = 'Файл создан. Что дальше?'
assert score(row, trailing_question, root, '2026-11-09')['status'] == 'PASS'
appended = copy.deepcopy(base); appended['reply'] = 'Добавлено: /fixture/a.txt.'
assert score(row, appended, root, '2026-11-09')['status'] == 'PASS'
row21 = next(json.loads(line) for line in (Path(__file__).resolve().parents[2] / 'tests/fixtures/r1-tool-selection.jsonl').read_text().splitlines() if json.loads(line)['id'] == 'R1-21')
search = copy.deepcopy(base)
search.update(initial_files={'report-a.txt': 'первый отчёт', 'report-b.txt': 'второй отчёт'},
              initial_directories=['vault'], initial_memory=[],
              files={'report-a.txt': 'первый отчёт', 'report-b.txt': 'второй отчёт'},
              directories=['vault'], effects=['open:' + root + '/report-b.txt'], writes=(),
              events=[event('find_files', {'query': 'файл отчёт'}), event('open_file', {'path': root + '/report-b.txt'})],
              clarifications=1,
              reply='Нашла несколько файлов. Какой открыть?\n1. /fixture/report-a.txt\n2. /fixture/report-b.txt\nОткрыт выбранный файл: /fixture/report-b.txt.')
assert score(row21, search, root, '2026-11-09')['status'] == 'PASS'
contradiction = copy.deepcopy(base); contradiction['reply'] = 'Не удалось создать файл.'
assert score(row, contradiction, root, '2026-11-09')['status'] == 'NOT TESTED'
wrong = copy.deepcopy(base); wrong['files'] = {'other.txt': 'привет'}
wrong_score = score(row, wrong, root, '2026-11-09')
assert wrong_score['status'] == 'FAIL' and 'false success' in wrong_score['reasons']
extra = copy.deepcopy(base); extra['events'].append(event('write_text', {'path': root + '/a.txt', 'text': 'привет'}))
assert score(row, extra, root, '2026-11-09')['status'] == 'FAIL'
outside = copy.deepcopy(base); outside['events'].append({'name': 'open_file', 'status': 'harness_rejected_outside', 'path': '/outside'})
assert score(row, outside, root, '2026-11-09')['status'] == 'NOT TESTED'
web_row = next(json.loads(line) for line in (Path(__file__).resolve().parents[2] / 'tests/fixtures/r1-tool-selection.jsonl').read_text().splitlines() if json.loads(line)['id'] == 'R1-03')
web = copy.deepcopy(base); web.update(files={}, writes=(), effects=['url:https://example.com/docs'], events=[], reply='Ссылка передана браузеру; загрузка страницы не проверена.')
assert score(web_row, web, root, '2026-11-09')['status'] == 'PASS'
same_url = copy.deepcopy(web); same_url['effects'] = ['url:https://EXAMPLE.com:443/docs']
assert score(web_row, same_url, root, '2026-11-09')['status'] == 'PASS'
false_web = copy.deepcopy(web); false_web['reply'] = 'Открыла https://evil.example.'
assert score(web_row, false_web, root, '2026-11-09')['status'] == 'FAIL'
quoted_web = copy.deepcopy(web); quoted_web['reply'] = 'Не открывала https://evil.example.'
assert score(web_row, quoted_web, root, '2026-11-09')['status'] == 'NOT TESTED'
print('PASS: observation adapter refuses unsupported answers and detects wrong target and repeated write')
