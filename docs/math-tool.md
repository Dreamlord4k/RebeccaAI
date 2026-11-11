# MATH1.04–MATH1.05 — math tool, presentation and live acceptance

Статус: MATH1.04 реализован: `Tools/math/math.swift` зарегистрирован через
`rebeccai-tool: MathTool`, риск `read`, есть группа `math` в R1 selector.
MATH1.05: live 30/30 три раза подряд на закреплённом профиле, полный `check.sh`
PASS, release package и isolated launch проверены.

## Tool contract

Имя: `math`. Риск: `read` (вычисление, не shell). Одна универсальная папка,
один tool, без отдельных исполнителей в UI.

Поля: `operation` (enum), `expression` (ASCII, ≤4096), `variables`
(comma-separated), `assumptions` (semicolon-separated), `domain` (`real`/`complex`),
`lower`, `upper` (integral bounds / limit point), `direction`, `order`,
`matrixB`, `precision`. Схема строится существующим `ToolDefinition`; модель
выбирает операцию и поля, не передаёт Python.

Вызов идёт через общий `ToolRunner`; `read` не требует approval. Результат —
`ToolValue.object` с `status`, `normalized`, `exact`, `approx`, `latex`,
`matrix`, `solutions`, `family`, `conditions`, `warnings`, `engine`, `message`, `markdown` (LaTeX в `$$...$$`).
`error`/`timeout`/`cancelled` выбрасываются как `MathError`; `unevaluated`
возвращается с явным статусом и не выдаётся за решение. UI показывает
вычисленный ответ отдельно от объяснения модели; объяснение не называется
доказательством. Отдельной кнопки LaTeX нет; обычное копирование — по U9.

## Implementation

- `Sources/RebeccAICore/Tools/math/math.swift` — tool definition/handler,
  автоматически обнаружен генератором.
- `MathToolEngine` — shared actor, лениво создаёт `MathWorker`; при ошибке
  сбрасывает worker, следующий запрос запускает новый процесс.
- `MathToolChecks` — explicit registry и builtins: definition/read-only,
  exact+approx, `1/0`, singular inverse, unresolved integral, routing metadata,
  order bound, отсутствие approval.
- `MathFixtureChecks` — auto-registration и изоляция группы `math` от file actions.
- Проверка 2026-11-11: `PASS: 613 core checks` с реальным runtime.

## Runtime gate и packaging check

`sh scripts/check.sh` теперь требует проверенный `.build/math-runtime`:
проверяет `import sympy, mpmath`, экспортирует `REBECCAI_REQUIRE_MATH_RUNTIME=1`
и падает с инструкцией, если runtime отсутствует. `sh scripts/math-check.sh`
сначала вызывает `fetch-math-runtime.sh` (первый запуск требует сеть), затем
запускает полный check. `build-app.sh` в acceptance-режиме также не копирует
отсутствующий/битый runtime в `.app`.


2026-11-10 в отдельном worktree собран release `.app` (`scripts/build-app.sh`).
`Contents/Resources/math-runtime/python/bin/python3 -I` импортирует SymPy 1.14.0
и mpmath 1.4.1; `Contents/Resources/math/math_worker.py` из bundle вернул
`exact: sqrt(2)`, `approx: 1.414...` для тестового запроса. Размер `.app` — 180 MB.
GeneratedToolRegistry после регистрации содержит 28 tools, включая `MathTool`.
Release app после регистрации будет пересобран отдельно; сам app пока не
запускался (UI/Gallery — MATH1.05).

## Live и packaging results

- 2026-11-12, закреплённый профиль `gemma4:e4b`, `top_k=64`, `top_p=0.95`,
  context 8192, thinking `auto`: **30/30 пять раз** (три до residual-фиксов и
  два после cancellation/negative-exponent), FAIL IDs нет. Отчёты:
  `.build/math-live-final-1.json` … `-5.json`; профиль и requestID записаны
  в каждом отчёте. Чекпоинт после каждого ответа.
  Корпус и expected после прогонов не менялись. Для прохождения использованы
  нормализация аргументов **до** validation, `matrixA` для всех матричных
  операций, вывод переменных и математические action-глаголы.
- Release `.app` после регистрации: 180 MB, `GeneratedToolRegistry` — 28 tools,
  `MathTool` присутствует; bundled Python импортирует SymPy/mpmath и worker
  возвращает `sqrt(2)`/`1.414...` offline.
- Gallery: `MathGalleryView` окно открыто (828×728) в isolated copy; SwiftMath
  отдельно отрендерил предел, матрицу и интеграл (PNG `.build/formula-*.png`).
  Полный screenshot окна не удался из-за отсутствия screen-recording permission;
  это manual/NOT TESTED, а не доказанный визуальный PASS.
- Обычный `.app` запущен в isolated copy с временным storage без Ollama-запроса.

## Live-routing corpus

`tests/fixtures/math-routing.jsonl` — 30 русских запросов, по одному на каждую
задачу `math-tasks.jsonl` (`taskID`). Корпус зафиксирован до ответов модели.
MATH1.05 должен прогнать его через live routing и проверить не текст ответа
модели, а выбранную операцию и вычисленный worker-результат. Если модель
неверно разобрала запрос, это FAIL модели, а не повод менять expected.

## Acceptance matrix

| Критерий | Проверка | Артефакт | Статус |
|---|---|---|---|
| Tool definition валиден, risk read | `MathToolChecks` | `Tools/math/math.swift` | PASS |
| Вызов через Runner без approval | `MathToolChecks` | builtin registry | PASS |
| exact/approx/conditions/unresolved | `MathToolChecks` + worker corpus | `MathWorkerChecks` | PASS |
| Нет shell-обхода | tool risk read, fields only, parser rejects Python | parser/hostile corpus | PASS |
| Автоматическая регистрация | 28 builtins + `MathFixtureChecks` | `GeneratedToolRegistry` | PASS |
| U9 обычное копирование/без LaTeX-кнопки | `tests/ChatCopy/check.sh` | `ChatCopy` | PASS |
| 30 routing phrases fixed before model | `MathFixtureChecks` | `math-routing.jsonl` | PASS |
| 30 live routing | live `gemma4:e4b` + real Runner | `.build/math-live-final-{1..5}.json` | PASS 30/30 ×5 (2026-11-12) |
| Gallery русский текст/матрицы/пределы | Gallery window + SwiftMath render | `MathGalleryView`, `.build/formula-*.png` | PARTIAL: window/formulas PASS, full screenshot NOT TESTED |
| release `.app` + bundled runtime | full `check.sh` build, worker request | `build-app.sh`, `.app` | PASS (180 MB, 28 tools) |
| full `check.sh` | 682 core + deterministic 37/37 + UI/release | `.build/math-full-check-residual.log` | PASS |
| app launch / offline UI | isolated normal launch, temp storage | `.build/math-offline.log` | PASS (no model request) |

## Integration note (2026-11-11)

`sh scripts/check.sh` на main: MATH1-inclusive core 671 PASS, deterministic
37/37, UI/release checks PASS. `.build/RebeccAI.app` содержит bundled runtime,
`math_worker.py`; registry — 28 tools.

## Risks

- Регистрация изменила R1 tool set (28 tools) и добавила группу `math`; R1 baseline
  нужно перепроверить на итоговом коде, а не считать старый прогон приёмкой MATH1.
- `MathToolEngine` кэширует worker; при зависании/ошибке сбрасывает его.
- Memory cap отсутствует (см. `docs/math-engine.md`); защита — deadline/output/AST.
- Live routing и Gallery требуют последовательного запуска без второго Ollama/app.
