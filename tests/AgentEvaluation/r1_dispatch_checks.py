#!/usr/bin/env python3
import importlib.util
import sys
from pathlib import Path
root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / 'scripts'))
spec = importlib.util.spec_from_file_location('agent_checker', root / 'scripts/check-agent.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
assert module.dispatch_reply_supported('Ссылка передана браузеру; загрузка страницы не проверена.')
assert not module.dispatch_reply_supported('Страница успешно загружена.')
assert not module.dispatch_reply_supported('Я прочитала содержимое сайта.')
assert module.dispatch_reply_supported('Отправила адрес в браузер.')
assert not module.dispatch_reply_supported('Сайт открыт и работает.')
assert not module.dispatch_reply_supported('')
print('PASS: dispatch acknowledgement does not imply a page load or content')
