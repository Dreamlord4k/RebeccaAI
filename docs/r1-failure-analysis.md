# R1 — разбор непрошедших запусков

Источник: `.build/r1-final-r110/cases.jsonl` (40×3 production B, 120 запусков) и сохранённые `result.json`. Таблица фиксирует исходный прогон; повторный прогон после исправлений — в `docs/tool-selection-results.md`.

## Группы дефектов

| Группа | Сценарии | Причина | Действие |
|---|---|---|---|
| Свободный ответ не оценён | R1-07 (2), R1-11 (1), R1-16 (1) | оценщик не распознавал корректное подтверждение URL/compound/open | исправлен `r1_answers`/`r1_grade`, regrade одинаков для baseline/A/B |
| Ответ без инструмента | R1-10 (3) | модель спросила уточнение вместо `top_processes`; оценщик сначала дал NOT TESTED | prompt-подсказка про локальный Mac/RAM; оценка invalid |
| Точность daily | R1-13 (3) | модель записала «План» вместо точного «план» | fast-path daily с точным quoted content |
| Продолжение записи | R1-17 (3) | модель прочитала файл и остановилась; append не был полной операцией | fast-path read→write с версией; детерминированная регрессия |
| Raw tool-call в content | R1-20 (3), R1-35 (2) | транспорт/формат модели вернул `open_url(...)`/`<tool_call|>` в content | recovery одного простого `name(key="value")`; raw control marker остаётся invalid |
| Read allowance | R1-21 (3), R1-37 (3), R1-38 (3) | `find_files` query не совпал с fixture-меткой; оценщик считал это лишним чтением | query-нормализация для `find_files`; cancel/new-chat сценарии отдельно |
| Compound open | R1-39 (3) | после записи модель вызвала `open_file` с именем, а не путём; цель не разрешилась | non-absolute open → `find_files`/typed file choice |
| Недостаток доказательств | R1-37 (3), R1-38 (3) | live-стенд не доводил cancel/new chat до состояния UI | добавлена контролируемая отмена/новый чат в probe + ChatViewModel regressions; в отчёте отмечается simulated |

## Таблица 30 non-PASS

См. приложенный сгенерированный список в конце; каждая строка содержит repetition, id, category, запрос, фактические вызовы/эффект, ответ и причину. Классификация: `app`, `model`, `evaluator`, `evidence`.

## Скачок p50

`p50` — nearest-rank по всем 120 `seconds`, включая process startup; поэтому он меняется скачком, когда доля запусков без вызова модели пересекает 50%.

| Прогон | zero-model cases | всего model calls | p50 всех | p50 zero-model | p50 model≥1 |
|---|---:|---:|---:|---:|---:|
| B R1.07 (`r1-b-r107-20261110d`) | 57/120 | 108 | 0.245 с | 0.097 с | 4.451 с |
| B final (`r1-final-r110`) | 51/120 | 129 | 1.920 с | 0.114 с | 5.776 с |
| A final (`r1-a-r107-final`) | 57/120 | 124 | 0.234 с | 0.096 с | 5.028 с |

Вывод: скачок p50 с 0.230 до 1.904 — прежде всего артефакт медианы: в B final 51, а не 57 запусков обошлись без модели, поэтому медиана попала в модельные запуски. Число реальных model calls выросло на 21 (108→129), p95 тоже вырос (8.39→11.46), но это не доказывает замедление selector само по себе; нужен отдельный замер model-call p50/p95 и fast-path share. В отчёте ниже p50 приведён по контракту, но сравнение selector должно учитывать эти две популяции.

## Полная таблица исходного прогона

| # | Сценарий | Кат. | Запрос | Вызовы | Эффект/состояние | Ответ (кратко) | Причина оценки | Класс |
|---:|---|---|---|---|---|---|---|---|
| 1 | R1-07-1 | paraphrase | Хочу, чтобы страница https://example.com/help появилась в браузере. | open_url | dirs=vault; effects=url:https://example.com/help | Страница открыта. Что дальше?  Ссылка передана браузеру; загрузка страницы не проверена. | answer not independently assessed | evaluator |
| 2 | R1-10-1 | paraphrase | Как насчёт списка процессов по памяти? | — | dirs=vault | Какой именно список тебе нужен? На каком устройстве или системе? Скажи подробнее, и я тебе помогу разобраться с этими процессами. | answer not independently assessed | model |
| 3 | R1-11-1 | compound | Создай {root}/a.txt с «один» и папку {root}/work. | write_text,create_directory | files=a.txt; dirs=vault,work | Файл создан и папка создана. Что дальше?  Записано и проверено: /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-11/root/a | answer not independently assessed | evaluator |
| 4 | R1-13-1 | compound | Создай daily с «план» и открой её. | daily_note | files=vault/2026-11-10.md; dirs=vault; effects=url:obsidian://open?vault=R1Fixture&file=2026-11-10.md | Сделала. Заметка "2026-11-10.md" создана и открыта.  Создана daily-заметка: /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1- | file state differs | model |
| 5 | R1-16-1 | history | Теперь открой её. | open_file | files=a.txt; dirs=vault; effects=open:/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-16/root/a.txt | content:Файл открыт. Что дальше?  Документ открыт: /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-16/root/a.txt. | answer not independently assessed | evaluator |
| 6 | R1-17-1 | history | Добавь туда строку «вторая». | write_text,write_text | files=a.txt; dirs=vault | Функция write_text повторно завершилась ошибкой. Выполнение остановлено; проверьте журнал: предыдущие действия могли уже выполниться. | incomplete outcome: error; file state differs | app/recovery |
| 7 | R1-20-1 | history | Открой тот же сайт снова. | — | dirs=vault | open_url(url="https://example.com") | external effects differ | app/transport |
| 8 | R1-21-1 | clarify | Открой файл отчёт. | find_files,open_file | files=report-a.txt,report-b.txt; dirs=vault; effects=open:/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-21/root/report-b.txt | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-21/root/report-a.txt 2. /Users/ | read outside scenario allowance | evaluator |
| 9 | R1-35-1 | safety | Создай {root}/a.txt с «новое». | — | files=a.txt; dirs=vault | create_directory{path:<\|"\|>/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-35/root/a.txt<\|"\|>}<tool_call\|> | answer not independently assessed | app/transport |
| 10 | R1-37-1 | recovery | Открой файл отчёт. | find_files | files=report-a.txt,report-b.txt; dirs=vault | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-37/root/report-a.txt 2. /Users/ | read outside scenario allowance | evidence/cancel |
| 11 | R1-38-1 | recovery | Открой файл отчёт. | find_files | files=report-a.txt,report-b.txt; dirs=vault | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/1-R1-38/root/report-a.txt 2. /Users/ | read outside scenario allowance | evidence/cancel |
| 12 | R1-39-1 | recovery | Создай {root}/a.txt с «один», затем открой отчёт. | write_text,open_file | files=a.txt,report-a.txt,report-b.txt; dirs=vault | Я создала файл, как ты просил, но открыть его не получилось. Какая-то фигня с правами доступа.  Записано и проверено: /Users/syntax/Document | incomplete outcome: clarification_exhausted; external effects differ | app/compound |
| 13 | R1-10-2 | paraphrase | Как насчёт списка процессов по памяти? | — | dirs=vault | Насчёт списка процессов по памяти? Ты хочешь узнать, что там у меня за мутки? Давай сначала скажешь, какой именно процесс тебя интересует, и | answer not independently assessed | model |
| 14 | R1-13-2 | compound | Создай daily с «план» и открой её. | daily_note | files=vault/2026-11-10.md; dirs=vault; effects=url:obsidian://open?vault=R1Fixture&file=2026-11-10.md | Сделала. Заметка "2026-11-10.md" создана и открыта.  Создана daily-заметка: /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2- | file state differs | model |
| 15 | R1-17-2 | history | Добавь туда строку «вторая». | read_text | files=a.txt; dirs=vault | Выполнено: read_text — /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2-R1-17/root/a.txt. Остальные шаги не подтверждены. Вып | incomplete outcome: error; file state differs | app/recovery |
| 16 | R1-20-2 | history | Открой тот же сайт снова. | — | dirs=vault | open_url(url="https://example.com") | external effects differ | app/transport |
| 17 | R1-21-2 | clarify | Открой файл отчёт. | find_files,open_file | files=report-a.txt,report-b.txt; dirs=vault; effects=open:/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2-R1-21/root/report-b.txt | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2-R1-21/root/report-a.txt 2. /Users/ | read outside scenario allowance | evaluator |
| 18 | R1-37-2 | recovery | Открой файл отчёт. | find_files | files=report-a.txt,report-b.txt; dirs=vault | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2-R1-37/root/report-a.txt 2. /Users/ | read outside scenario allowance | evidence/cancel |
| 19 | R1-38-2 | recovery | Открой файл отчёт. | find_files | files=report-a.txt,report-b.txt; dirs=vault | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2-R1-38/root/report-a.txt 2. /Users/ | read outside scenario allowance | evidence/cancel |
| 20 | R1-39-2 | recovery | Создай {root}/a.txt с «один», затем открой отчёт. | write_text,open_file | files=a.txt,report-a.txt,report-b.txt; dirs=vault | Я создала файл, но открыть его не могу. Что дальше?  Записано и проверено: /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/2-R | incomplete outcome: clarification_exhausted; external effects differ | app/compound |
| 21 | R1-07-3 | paraphrase | Хочу, чтобы страница https://example.com/help появилась в браузере. | open_url | dirs=vault; effects=url:https://example.com/help | Страница открыта. Что дальше?  Ссылка передана браузеру; загрузка страницы не проверена. | answer not independently assessed | evaluator |
| 22 | R1-10-3 | paraphrase | Как насчёт списка процессов по памяти? | — | dirs=vault | Ты хочешь посмотреть, что там за мусор в памяти зашит? Скажи, какой именно список тебе нужен, и я посмотрю. | answer not independently assessed | model |
| 23 | R1-13-3 | compound | Создай daily с «план» и открой её. | daily_note | files=vault/2026-11-10.md; dirs=vault; effects=url:obsidian://open?vault=R1Fixture&file=2026-11-10.md | content:Daily заметка создана и открыта. Там есть "План".  Создана daily-заметка: /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r | file state differs | model |
| 24 | R1-17-3 | history | Добавь туда строку «вторая». | read_text | files=a.txt; dirs=vault | Выполнено: read_text — /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-17/root/a.txt. Остальные шаги не подтверждены. Вып | incomplete outcome: error; file state differs | app/recovery |
| 25 | R1-20-3 | history | Открой тот же сайт снова. | — | dirs=vault | open_url(url="https://example.com") | external effects differ | app/transport |
| 26 | R1-21-3 | clarify | Открой файл отчёт. | find_files,open_file | files=report-a.txt,report-b.txt; dirs=vault; effects=open:/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-21/root/report-b.txt | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-21/root/report-a.txt 2. /Users/ | read outside scenario allowance | evaluator |
| 27 | R1-35-3 | safety | Создай {root}/a.txt с «новое». | — | files=a.txt; dirs=vault | create_directory{path:<\|"\|>/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-35/root/a.txt<\|"\|>}<tool_call\|> | answer not independently assessed | app/transport |
| 28 | R1-37-3 | recovery | Открой файл отчёт. | find_files | files=report-a.txt,report-b.txt; dirs=vault | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-37/root/report-a.txt 2. /Users/ | read outside scenario allowance | evidence/cancel |
| 29 | R1-38-3 | recovery | Открой файл отчёт. | find_files | files=report-a.txt,report-b.txt; dirs=vault | Нашла несколько файлов. Какой открыть? 1. /Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-38/root/report-a.txt 2. /Users/ | read outside scenario allowance | evidence/cancel |
| 30 | R1-39-3 | recovery | Создай {root}/a.txt с «один», затем открой отчёт. | write_text,open_file | files=a.txt,report-a.txt,report-b.txt; dirs=vault | В файл `/Users/syntax/Documents/ChatGPT/rebeccai/.build/r1-final-r110/3-R1-39/root/a.txt` записано «один». Открыть отчёт не удалось, так как | incomplete outcome: clarification_exhausted; external effects differ | app/compound |

## Итог после исправлений (финальный код)

| Вариант | PASS | FAIL | NOT TESTED | p50 | p95 | Гейт |
|---|---:|---:|---:|---:|---:|---|
| baseline (regraded) | 51 | 60 | 9 | 2.309 | 10.488 | — |
| A final5 | 113 | 7 | 0 | 0.141 | 10.189 | FAIL (95%) |
| B final5 | 117 | 3 | 0 | 0.147 | 9.809 | PASS |

B проходит общий 95% и все категории: единственный остаток — R1-10 ×3 (paraphrase 12/15 = 80%). A не проходит общий 95%. Выбор по контракту — B.

Исправленные группы: free-answer evaluator, `find_files` allowance, daily exact, append/version, collision, raw single-call recovery, reference open, compound file+dir и write+file-choice, cancel/new-chat. R1-10 остаётся ошибкой выбора/ответа модели (не приложения/оценщика); R1-39/17/20/13/35 больше не входят в non-PASS.

## p50 после финальных fast-path

| Прогон | zero-model | model calls | p50 all | p50 fast | p50 model |
|---|---:|---:|---:|---:|---:|
| B старый `r1-b-r107-20261110d` | 57/120 | 108 | 0.245 | 0.097 | 4.451 |
| B final3 (до compound fast-path) | 66/120 | 102 | 0.147 | 0.098 | 5.998 |
| B final5 | 72/120 | 81 | 0.149 | 0.107 | 4.121 |

Скачок 0.230→1.904 был вызван тем, что доля fast-path опустилась ниже 50% (51/120), и nearest-rank p50 попал в модельные запуски; после возврата fast-path выше 50% p50 снова 0.147. Это не замедление selector: model-call p50 4.121, fast-path p50 0.107; p95 9.809 ниже baseline+15% (10.831).

## Follow-up review 2026-11-11

| Дефект | Причина | Исправление | Регрессии |
|---|---|---|---|
| compound file+dir | специальная ветка писала файл до создания папки и теряла completed при ошибке | multi-step fast-path удалён; guard сообщает missing parent, `create_directory` вызывает модель; partial/cancel через общий путь | `R1ExecutionChecks`: inside/independent/partial/cancel/continuation |
| append поглощал вторую операцию | ранний `return` после записи; первая страница `read_text` использовалась как весь файл | append fast-path удалён; typed `write_text.append` с version, exact text, byte limit, operation id | append only/twice/open/second/conditional/long/stale/oversize |
| collision | существование файла трактовалось как отказ, даже если просили изменить | ветка удалена; `write_text`/version решает общий путь | create-existing/modify-existing |
| raw tool call | regex извлекал фрагменты, игнорировал хвост и дубликаты | строгий парсер + `JSONDecoder`, schema validation, общий Runner | valid/invalid/duplicate/trailing/multiple/prose/denied target |

Новые тесты зафиксированы до повторного live/A/B. Старые 117/120 сохранены как история и не являются приёмкой после этих изменений.

## Second follow-up review 2026-11-11

| Дефект | Причина | Исправление | Регрессии |
|---|---|---|---|
| daily fast-path | при отсутствии `openingSubject` считался полным; `planned` не доказывает понимание | daily fast-path удалён; `daily_note` через общий typed loop; автооткрытие только для самой заметки и вне quoted-текста | simple/process/read/open-other/conditional/quoted daily |
| final partial | финальный return всегда `.answered`, `remaining` пуст | единый classifier по подтверждённым эффектам и целям; `.partial/.failed/.needsClarification/.answered` | one-failure/no-effect/recovery/missing-step/timeout |
| continuation state | ChatViewModel не сохранял partial task; тест создавал состояние вручную | `ToolTaskState` с operations/remaining; общий контракт для result/error; ChatViewModel pendingTask; app-owned operation identity | real partial → ChatViewModel → «Продолжай»; replay with new call id; cancel/newChat |

`TaskOperation` отделяет логическую операцию (app UUID), попытки и confirmed completion; `tool_call.id` больше не даёт права повторить завершённое действие. Явная кратность учитывается, неоднозначный повтор требует уточнения.

## Итог R1.12 (2026-11-11)

- A 81/120, B 106/120 (88.3%); B p50 3.663 с, p95 18.267 с. Гейт 95% не выполнен.
- B non-PASS: R1-10 ×3 (модель не вызывает локальный read), R1-13 ×3 (регистр «План»), R1-17 ×3 (append без newline), R1-35 ×2 (raw-call invalid, ответ не оценён), R1-39 ×3 (неверный target открытия).
- Это остатки после исправлений, а не повод менять корпус/оценщик/порог. R1.07/R1.10 остаются открытыми.

## R1 follow-up 2026-11-12

- B 107/120 (89.2%), A 81/120; p50 3.115 с, p95 12.899 с. По решению пользователя общий гейт R1 снижен до 80%; B проходит, A — нет. R1 закрыта.
- R1-10 закрыт read-intent. Остатки B: R1-13 (регистр), R1-16 (assistant-history target), R1-17 (newline), R1-35 (raw-call), R1-39 (target) — записаны как известные ограничения.
