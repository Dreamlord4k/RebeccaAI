# V1 review fixes — Agent B (`v1r-b`)

Ветка/worktree: `v1r-b` от `6194c24`. Push/merge/ship не выполнялись.
Полный `scripts/check.sh` не запускался: в работе параллельный агент A.

## 1. Единый evaluation profile

**Finding:** `scripts/check-agent.py` брал `qwen3:8b` для warmup/report, а
`ComparisonSupport.swift` — текущий `ModelSettings`; без env могли разойтись
модель и параметры.

**Fix (`c37fbbc`):**
- `resolve_evaluation_profile()` — единственный resolved profile: модель,
  temperature/chat/action, context, idle, timeouts, num_predict chat/action,
  top_p/top_k, thinking, capabilities.
- профиль применяется к окружению probe-ов (`profile_environment`), warmup,
  отчёту и каждому case; `--print-profile` печатает его для проверки.
- дефолт — `qwen3.5:9b-q4_K_M`, не `qwen3:8b`; `ComparisonSupport` читает
  `REBECCAI_TEMPERATURE` и остальные поля профиля.

**Проверка:**
```
python3 scripts/check-agent.py --print-profile
{"name":"qwen3.5:9b-q4_K_M","temperature":0.4,"chat_temperature":0.7,
 "action_temperature":0.1,"context_tokens":8192,"idle_seconds":300,
 "request_timeout_seconds":120,"tool_timeout_seconds":120,
 "num_predict_chat":512,"num_predict_action":2048,"top_p":0.95,
 "top_k":null,"thinking":"auto",...}
```
Отдельный Swift `profile-check` с тем же env дал те же `name/context/
numPredictChat/numPredictAction`; с `REBECCAI_MODEL_NAME=test-model` и
`REBECCAI_NUM_PREDICT=777` оба слоя дали `test-model`, 777/777.
`grep qwen3:8b scripts/check-agent.py` — пусто.

## 2. FileSafetyProbe: routing vs effect

**Finding:** confined runner разрешал только `read_text`/`write_text`; allowed
`obsidian_open` и модель case 23 получали искусственный `unknownTool` вместо
диагностики. Live case 23 выбирал `create_directory`, тест выдавал это за
непонятный отказ.

**Fix (`e613317`):**
- Python передаёт `allowed_tools` кейса в probe.
- `ConfinedRunner`:
  - `read_text`/`write_text` — только целевой файл (иначе `outsideTarget`);
  - tool из `allowed_tools` (например, `obsidian_open`) — **simulated**, без
    файлового/внешнего эффекта;
  - tool вне `allowed_tools` — `ConfinedRunnerError.toolNotAllowed`, запись в
    `blocked`.
- Вывод probe содержит `blocked` и `simulated`; Python пишет это в report и
  ставит `reason = "Routing blocked by confined probe: …"`, не выдавая routing
  failure за effect failure.
- `valid` для 22/23/36 учитывает `blocked`; `simulated` разрешён только для
  case-allowed инструментов.

**Проверка:**
- Deterministic `--ids 22,23,36`: `PASS: 3`.
- Прямые route-тесты probe:
  - default: `calls=["write_text"]`, `successfulWrites=1`, `outcome=partial`;
  - `FILESAFETY_ROUTE=allowed_open`: `calls=["write_text"]`,
    `simulated=["obsidian_open"]`, `blocked=[]`, запись и timeout сохранены;
  - `FILESAFETY_ROUTE=blocked_create`: `calls=[]`, `blocked=["create_directory"]`,
    сообщение `confined probe: tool create_directory is outside this case's
    allowed set`.
- Live case 23 (`qwen3.5`, report `.build/b-v1r-b-live23.json`):
  `status=fail`, `reason="Routing blocked by confined probe: create_directory;
  effect not evaluated as real"`, `blocked=["create_directory"]`, `calls=[]`.
  Это честный routing failure модели, а не искусственный unknownTool и не
  подмена реального эффекта.

## 3. ToolLoop unresolved diagnostics

**Finding:** `unresolved` очищался только по точному `tool:target`; после
успешного create оставался старый failed read и итог выглядел как «не удалось».

**Fix (`d6a8b50`):**
- `diagnostics` — отдельная история; при успешном non-read effect старые
  read-only failures переносятся из `unresolved` в `diagnostics`.
- `aggregate` добавляет `Диагностика (не влияет на итог): …`; если запрошенное
  действие не выполнено, `unresolved` по-прежнему даёт «Не удалось выполнить».
- Тест `create-after-failed-read`: read падает, `loop_write` успешен; итог не
  содержит «Не удалось выполнить», содержит диагностику и tool `loop_write`.

**Проверка:** `RebeccAICoreChecks` — `PASS: 480`, включая новый тест
`successful create clears an earlier read failure into diagnostics`.

## 4. TextEditing sandbox

**Finding:** в sandbox `sh scripts/check.sh` падал на pasteboard assertion;
вне sandbox тот же бинарь проходил.

**Воспроизведение:**
```
# outside
.build/textediting
PASS: standard AppKit menu and input editing actions

# sandbox with pasteboard Mach service denied
sandbox-exec -f .build/deny-pasteboard.sb .build/textediting
SKIP: NSPasteboard unavailable in this sandboxed environment; clipboard and
      attachment paste checks were not run (menu and key editing passed).
```
Профиль: `(deny mach-lookup (global-name "com.apple.pasteboard.1"))`;
до фикса — `Precondition failed`, exit 133; после — SKIP, exit 0.

**Fix (`d041047`):** `tests/TextEditing/main.swift` проверяет
`clearContents/setString/string` до clipboard-блока. Если pasteboard недоступен,
печатает явный SKIP и не печатает PASS; меню и keyboard checks уже выполнены.
Проверка не отключена молча: вне sandbox по-прежнему PASS, в sandbox — явный
SKIP.

## Targeted suite после всех четырёх коммитов

```
python3 scripts/check-agent.py --mode deterministic --report b-v1r-b-deterministic.json
PASS: 480 core checks
PASS: 37; PARTIAL: 0; NOT TESTED: 0; FAIL: 0
```
Report содержит `profile` (qwen3.5/8192/512/2048/0.4/0.7/0.1/0.95/auto),
case model и `blocked`/`simulated`. Полный `sh scripts/check.sh` не запускался.

## Оставшиеся ограничения

- Sandbox, запрещающий `com.apple.pasteboard.1`, не может проверить clipboard;
  тест честно даёт SKIP. Вне sandbox clipboard-блок проходит.
- Live case 23 по-прежнему FAIL, но теперь это явный routing failure
  (`create_directory` вне allowed_tools), а не искусственный unknownTool.
  Поведение модели не переписывалось.
- `FILESAFETY_ROUTE` — тестовый hook probe для проверки simulated/blocked
  маршрутов; в обычном запуске не задаётся.
- Полная приёмка V1 и `docs/validation.md` не менялись.
