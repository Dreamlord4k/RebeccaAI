# MATH1 — проверяемая математика

Статус: MATH1.01–MATH1.04 реализованы; MATH1.05 live 30/30 ×3 PASS, release и
offline worker проверены. Полный `check.sh` пока PARTIAL из-за несвязанного R1
теста `desired local read`; после его исправления нужен финальный повтор.
Полный screenshot Gallery ограничен разрешением macOS — manual/NOT TESTED.

## Границы

В область входят: арифметика, simplify/factor/expand, уравнения и линейные системы,
производные, интегралы, односторонние пределы, матричные determinant/rank/inverse/
multiply/transpose. Exact-результат отделён от приближения. Общего пошагового решателя,
доказательств, OCR и распознавания рукописи нет.

Модель выбирает операцию и формирует ограниченные поля. Считает библиотека в
изолированном worker. Объяснение модели показывается отдельно и не называется
доказательством или проверкой вычисленного результата.

## Вычислитель и поставка (вариант A, согласован пользователем)

| Компонент | Версия | Лицензия | SHA256 |
|---|---|---|---|
| CPython (python-build-standalone) | 3.13.18+20261026, aarch64-apple-darwin, install_only_stripped | PSF / MPL-2.0 для сборочных файлов | `8392b6ea51d94391befb2c31ebe75463f045d0b69dfcf5e1bb3234e1f5fa3405` |
| SymPy | 1.14.0 | BSD-3-Clause | `e091cc3e99d2141a0ba2847328f5479b05d94a6635cb96148ccb3f34671bd8f5` |
| mpmath | 1.4.1 | BSD-3-Clause | `dc4f0ea2304480d4a9a48a94c1020571558ade522b44a6912efac63a586e140f` |

Поставка: `scripts/fetch-math-runtime.sh` скачивает pinned-артефакты, проверяет
SHA256 и ставит SymPy/mpmath в `.build/math-runtime/python`. Скрипт не входит в
production-путь приложения и не выполняется при каждом запуске. `build-app.sh`
копирует готовый runtime в `Contents/Resources/math-runtime`; worker-скрипт —
`Contents/Resources/math/math_worker.py`. Приложение не использует системный
Python, пользовательские site-packages и сеть. Если runtime отсутствует или
повреждён, math tool возвращает `unavailable`, а не пытается выполнить
`python3` из PATH.

Измерено на этом Mac: runtime 152 MB на диске, загрузки 39 MB. Это факт замера,
не бюджет; размер .app увеличивается примерно на эту величину.

## Граница доверия

```
user text -> model -> typed tool fields -> Swift lexer/parser -> AST JSON
          -> isolated Python worker -> whitelist AST -> SymPy -> typed JSON
```

- Сырой пользовательский текст никогда не передаётся в `eval`, `exec`, `sympify`
  или `parse_expr`. Swift-парсер строит собственный AST; worker преобразует AST
  в SymPy объекты только через whitelist операций/функций.
- В грамматике нет строк, импортов, атрибутов, индексов, comprehensions, файлов,
  сети и доступа к процессам. Неизвестный токен/символ/функция — ошибка до
  вычисления.
- Worker не получает shell-команд от модели. Запуск процесса — только доверенный
  Swift-код с фиксированным executable и аргументами.
- Модель не может объявить математический эффект выполненным без результата
  сервиса. `unresolved`/`error` не выдаются за решение.
- Tool имеет риск `read` (вычисление), не требует shell approval и не обходит
  политику Runner.

## Грамматика

Числа: целые, десятичные и научная запись; хранятся как точные рациональные.
Операторы: `+`, `-`, `*`, `/`, `^` (правая ассоциативность), унарный минус,
скобки. Функции whitelist: `abs`, `sqrt`, `exp`, `log`, `ln`, `sin`, `cos`, `tan`,
`asin`, `acos`, `atan`, `sinh`, `cosh`, `tanh`, `factorial`. Константы: `pi`, `e`,
`oo` (бесконечность). Символы — только объявленные в `variables` (латинские
имена); `pi`, `e`, `oo` зарезервированы. Уравнения разделяются `;`, матрицы
записываются как `[[...],[...]]`; умножение матриц использует отдельное поле
`matrixB`. Implicit multiplication не поддерживается: нужен явный `*`.

Assumptions: только `var>0`, `var>=0`, `var<0`, `var<=0`, `var!=0`, `var real`,
`var positive`, `var negative`, `var integer`. Противоречивые assumptions —
ошибка до вычисления. `domain`: `real` (по умолчанию) или `complex`.

## Численные пределы (начальные, до измерения на Mac)

| Предел | Значение | Проверка |
|---|---:|---|
| Длина expression | 4096 UTF-8 байт | до токенизации |
| Глубина AST/скобок | 32 | парсер |
| Узлов AST | 512 | после парсинга |
| Цифр в целом литерале | 200 | лексер |
| Модуль целой степени | 1000 | константное свёртывание до worker |
| log10 результата | 1000 | AST-валидация до worker |
| Аргумент factorial | 1000 | AST-валидация |
| Матрица | 10×10 | размеры до worker |
| Уравнений в системе | 8 | разбор `;` |
| Переменных | 8 | поле `variables` |
| Точность approx | 100 значащих цифр | поле `precision` |
| Время вычисления | 10 с | deadline worker + внешний kill |
| Размер ответа | 64 KiB | worker и Swift |
| Решений в ответе | 20 | worker |
| Строка решения | 4096 байт | worker |

Ограничение памяти: **жёсткий RLIMIT_AS/DATA/RSS на этом macOS недоступен**
(`setrlimit` возвращает `current limit exceeds maximum limit`, `ulimit -v/-m/-d`
возвращает `Invalid argument`). Поэтому v1 не обещает memory cap; защита —
AST-лимиты, 10-секундный deadline, kill process group и bounded output. Это
ограничение нужно явно показывать в validation, а не выдавать за жёсткий лимит.

## Операции и результат

Операции: `evaluate`, `simplify`, `factor`, `expand`, `solve`, `derivative`,
`integral`, `limit`, `determinant`, `rank`, `inverse`, `multiply`, `transpose`.

Результат — типизированный JSON:

```json
{
  "requestID": "uuid",
  "status": "exact|conditions|unevaluated|error|timeout|cancelled",
  "operation": "solve",
  "normalized": "x + y = 1",
  "exact": "x = 1 - y",
  "approx": null,
  "latex": "x = 1 - y",
  "solutions": [],
  "conditions": ["y is real"],
  "warnings": [],
  "errorCode": null,
  "engine": {"name": "sympy", "version": "1.14.0"},
  "elapsedMs": 12
}
```

- `exact` — точное выражение/значение; `approx` — только числовое приближение,
  никогда не подменяет exact.
- `no-solution` (пустое множество), `infinite-family` (параметрическое семейство),
  `unevaluated` (библиотека не смогла) и `error` — разные статусы. Пустой ответ
  не маскируется под решение.
- `conditions` содержат assumptions и исключённые точки (например, `x != 1` после
  сокращения дроби); они не являются доказательством.
- LaTeX генерирует библиотека; UI рендерит его через существующий SwiftMath.

## Worker protocol

Один процесс — один запрос, JSON строка в stdin, одна JSON строка в stdout.
`requestID` возвращается без изменений. Worker запускается с `-I` (изолированный
Python), минимальным окружением и явным `site-packages` runtime. Внутри worker:
`RLIMIT_CPU` 10 с, `RLIMIT_FSIZE` 1 MiB, `signal.alarm` как второй deadline.
Swift-родитель: внешний deadline 12 с, `SIGTERM`, затем `SIGKILL` всей process
group; новый запрос не начинается, пока предыдущий worker не завершён/убит.
stderr ограничен 4 KiB и не попадает в пользовательский ответ.

## Корпуса

- `tests/fixtures/math-tasks.jsonl` — 30 фиксированных задач: 5 arithmetic,
  5 simplify/factor/expand, 5 equations/systems, 8 calculus, 7 matrix.
  Ожидания заданы независимыми известными значениями/подстановками, не ответами
  модели. Поля: operation, expression, variables, assumptions, domain, границы,
  order, matrixB, expectedStatus/Exact/Solutions/Family/Matrix, reference.
- `tests/fixtures/math-hostile.jsonl` — 19 hostile/oversized случаев: длина,
  глубина, узлы, цифры, степень, factorial, размер/прямоугольность матрицы,
  неизвестная функция/символ, Python-синтаксис, атрибут, assumptions,
  деление на ноль, вложенная степень.

Пороговые значения и expected зафиксированы до ответов модели; после FAIL они не
меняются. Live-routing 30 задач выполнен на MATH1.05; результат 30/30, FAIL IDs нет.

## Spike ограничений worker

Команда: `xcrun swiftc -O spikes/math-worker/spawn_spike.swift -o .build/math-spawn-spike && .build/math-spawn-spike "$PWD"`.

Наблюдённый результат 2026-11-09:

```text
[cpu-ulimit] exit=-1 signal=24 killed=false elapsed=1.04s
[cpu-self-limit] exit=-1 signal=24 killed=false elapsed=2.02s
  stdout: RLIMIT_AS unavailable: current limit exceeds maximum limit
[memory-ulimit-v] exit=0 signal=0 killed=false elapsed=0.64s
  stdout: /bin/sh: line 0: ulimit: virtual memory: cannot modify limit: Invalid argument
6
[memory-self-limit] exit=0 signal=0 killed=false elapsed=0.49s
  stdout: RLIMIT_AS unavailable: current limit exceeds maximum limit
6
[group-timeout] exit=-1 signal=9 killed=true elapsed=1.01s
[sympy] exit=0 signal=0 killed=false elapsed=0.41s
  stdout: {"exact": "exp(x)*sin(x)/2 - exp(x)*cos(x)/2", "latex": "..."}
```

Вывод: CPU-limit (SIGXCPU, signal 24) и остановка process group (SIGKILL)
проверены на macOS; SymPy запускается из pinned runtime; memory rlimit
недоступен и зафиксирован как limitation. `posix_spawn` с
`POSIX_SPAWN_SETPGROUP` используется в spike, а не предполагается.

## Parser (MATH1.02)

`MathParser` — собственный рекурсивный descent/lexer. Он не вызывает `eval`,
`exec`, `sympify` или `parse_expr`; AST кодируется в JSON для worker. Проверки до
вычисления: длина, глубина скобок/AST, число узлов, цифры литерала, степень
(включая константную свёртку и `2^(2^1000)`), factorial, размеры/прямоугольность
матрицы, whitelist функций/символов, assumptions и поля, не применимые к операции.
`MathRequestParser` отделяет solve-уравнения, integral bounds, limit point,
matrixB и выдаёт типизированные коды ошибок.

Тест: `REBECCAI_CHECK_DIR=.build/math-check-data .build/.../RebeccAICoreChecks`
(или соответствующий `check.sh`). На 2026-11-09: `PASS: 524 core checks`, включая
все 30 задач и 15 hostile-случаев. Отдельный engine/security-прогон — MATH1.03/05.

## Worker (MATH1.03)

Один запрос — один процесс. `MathWorker` запускает `/bin/sh` с фиксированным
скриптом `ulimit -t 11 -f 1024; exec "$0" -I "$1"`, ставит `POSIX_SPAWN_SETPGROUP`,
пишет request в временный файл и читает bounded stdout/stderr из временного
каталога. Worker внутри ставит `RLIMIT_CPU=10`, `RLIMIT_FSIZE=1 MiB`,
`signal.alarm(10)`, `RLIMIT_CORE=0`; Swift-родитель ждёт с deadline 12 с,
`SIGKILL`-ит process group при timeout/cancel и не принимает новый запрос, пока
предыдущий worker жив (actor busy guard). После timeout/cancel/падения следующий
запрос получает новый процесс. Временные файлы удаляются; речь/пользовательские
файлы не журналируются.

`MathWorkerResult` типизирован: `exact`, `approx`, `latex`, `matrix`, `solutions`,
`family`, `conditions`, `warnings`, `errorCode`, `engine`, `elapsedMs`. `status`
различает `exact`, `conditions`, `no-solution`, `infinite-family`,
`unevaluated`, `error`, `timeout`, `cancelled`. Ошибки `singular-matrix`,
`division-by-zero`, `output-too-large`, `timeout`, `worker-failed` не выдаются за
решение. `MathWorker` не использует shell-команды модели; shell-обёртка —
фиксированный доверенный код.

Проверки на этом Mac (2026-11-12): `PASS: 665 core checks` с
`REBECCAI_REQUIRE_MATH_RUNTIME=1`; входят 30 corpus-задач, 19 hostile случаев,
singular inverse, `1/0`, односторонний предел, unresolved integral, а также
fake-worker timeout/cancel/restart/crash/invalid JSON/oversized output/busy, exact/approx. Реальный
engine-прогон помечен отдельно; без runtime тест печатает NOT TESTED (если не
задан `REBECCAI_REQUIRE_MATH_RUNTIME=1`).

## Acceptance matrix

| Критерий MATH1.01 | Проверка | Артефакт | Источник | Статус |
|---|---|---|---|---|
| 30 задач по всем категориям зафиксированы | JSONL parse/count | `tests/fixtures/math-tasks.jsonl` | real | PASS |
| 19 hostile/oversized зафиксированы | JSONL parse/count | `tests/fixtures/math-hostile.jsonl` | real | PASS |
| Версия/лицензия/поставка engine | pinned SHA + фактическая установка | `docs/math-engine.md`, `scripts/fetch-math-runtime.sh` | real | PASS |
| Остановка worker на macOS доказана | spike: CPU limit, group kill | `spikes/math-worker/` | real | PASS |
| Memory cap | spike: rlimit/ulimit | этот документ | real | NOT TESTED / недоступно; limitation |
| MATH1.02 parser | `MathParserChecks` + 30/15 corpus | `Sources/RebeccAICore/Math/`, `tests/RebeccAICoreChecks/MathParserChecks.swift` | real | PASS |
| MATH1.03 worker | `mathWorkerChecks` (real + fake) | `Sources/RebeccAICore/Math/MathWorker*.swift`, `resources/math/math_worker.py` | real + simulated | PASS |
| MATH1.04 tool/Runner | `MathToolChecks`, builtin registry, U9 copy | `Tools/math/math.swift` | real | PASS |
| MATH1.05 live 30 | live `gemma4:e4b` 30/30 ×3 | `.build/math-live-final-{1,2,3}.json` | real | PASS |
| MATH1.05 full check | `check.sh` | — | real | PARTIAL: blocked by unrelated R1 test `desired local read` |
| Gallery/package | Gallery window, SwiftMath render, release `.app` | `docs/math-tool.md` | real + manual limitation | PASS с manual NOT TESTED для screenshot |

MATH1.01 не означает приёмку вычислений, parser или tool. Соседние фазы не
закрываются этим документом.
