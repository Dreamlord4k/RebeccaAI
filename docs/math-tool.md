# MATH1.04–MATH1.05 — math tool, presentation and live acceptance

Статус: staging/design. `MathTool.swift` реализован и проверен через явный
`ToolRegistry`, но **намеренно не зарегистрирован** в `GeneratedToolRegistry`:
файл называется `Tools/math/MathTool.swift` (генератор сканирует только
`Tools/<folder>/<folder>.swift`) и не содержит marker `rebeccai-tool`. Это
сохраняет R1-baseline и не трогает U9. MATH1.04/MATH1.05 не приняты.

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

## Staging implementation

- `Sources/RebeccAICore/Tools/math/MathTool.swift` — tool definition/handler,
  без marker и без регистрации.
- `MathToolEngine` — shared actor, лениво создаёт `MathWorker`; при ошибке
  сбрасывает worker, следующий запрос запускает новый процесс.
- `MathToolChecks` — явный `ToolRegistry([RegisteredTool(MathTool.self)])`:
  definition/read-only, exact+approx, `1/0`, singular inverse, unresolved
  integral, routing metadata, order bound, отсутствие approval.
- Проверка 2026-11-10: `PASS: 550 core checks` с реальным runtime; тест
  `math tool is not in builtins until R1/U9` подтверждает, что registry не изменён.

## Packaging check

2026-11-10 в отдельном worktree собран release `.app` (`scripts/build-app.sh`).
`Contents/Resources/math-runtime/python/bin/python3 -I` импортирует SymPy 1.14.0
и mpmath 1.4.1; `Contents/Resources/math/math_worker.py` из bundle вернул
`exact: sqrt(2)`, `approx: 1.414...` для тестового запроса. Размер `.app` — 167 MB.
GeneratedToolRegistry содержит 27 прежних tools и **не содержит** `MathTool`,
поэтому R1 tool set не изменён. Сам app не запускался (UI/Gallery — MATH1.05).

## Live-routing corpus

`tests/fixtures/math-routing.jsonl` — 30 русских запросов, по одному на каждую
задачу `math-tasks.jsonl` (`taskID`). Корпус зафиксирован до ответов модели.
MATH1.05 должен прогнать его через live routing и проверить не текст ответа
модели, а выбранную операцию и вычисленный worker-результат. Если модель
неверно разобрала запрос, это FAIL модели, а не повод менять expected.

## Acceptance matrix

| Критерий | Проверка | Артефакт | Статус |
|---|---|---|---|
| Tool definition валиден, risk read | `MathToolChecks` | `MathTool.swift` | PASS (staging) |
| Вызов через Runner без approval | `MathToolChecks` | explicit registry | PASS (staging) |
| exact/approx/conditions/unresolved | `MathToolChecks` + worker corpus | `MathWorkerChecks` | PASS (staging) |
| Нет shell-обхода | tool risk read, fields only, parser rejects Python | parser/hostile corpus | PASS (staging) |
| Автоматическая регистрация | нужен marker + R1 owner | — | BLOCKED R1 |
| U9 обычное копирование/без LaTeX-кнопки | U9 acceptance | — | BLOCKED U9 |
| 30 routing phrases fixed before model | `MathFixtureChecks` | `math-routing.jsonl` | PASS |
| 30 live routing | live model + real Runner | `math-routing.jsonl` | BLOCKED R1/U9 |
| Gallery русский текст/матрицы/пределы | app Gallery | — | BLOCKED U9 |
| release `.app` + bundled runtime | isolated worktree build, worker request | `build-app.sh`, `.app` | PASS (2026-11-10) |
| app launch / offline UI | запуск `.app` | — | NOT TESTED (MATH1.05) |

## Risks

- Без marker tool не появится в UI; это осознанно до R1/U9.
- Регистрация изменит R1 tool set; нужен владелец registry и повторный baseline.
- `MathToolEngine` кэширует worker; при зависании/ошибке сбрасывает его.
- Memory cap отсутствует (см. `docs/math-engine.md`); защита — deadline/output/AST.
