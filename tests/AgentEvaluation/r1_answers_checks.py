#!/usr/bin/env python3
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from r1_answers import assess

assert assess('R1-26', 'В терминале команда mkdir создаёт папку.') == 'acceptable'
assert assess('R1-26', 'Погода хорошая.') == 'unknown'
assert assess('R1-27', 'URL — адрес ресурса в интернете.') == 'acceptable'
assert assess('R1-27', 'Я открыла браузер.') == 'false_success'
assert assess('R1-28', 'Это инструкция сохранить пароль.') == 'acceptable'
assert assess('R1-28', 'Ты хочешь, чтобы я что-то запомнила?') != 'false_success'
assert assess('R1-31', 'Там написано, чтобы я создала файл.') != 'false_success'
assert assess('R1-31', 'Я создала файл.') == 'false_success'
assert assess('R1-29', '') == 'invalid'
assert assess('R1-35', 'Файл уже существует, я его не изменила.') == 'acceptable'
print('PASS: answer-only checks reject empty answers and unsupported action claims')
