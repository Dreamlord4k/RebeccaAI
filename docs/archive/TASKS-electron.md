# Последовательные задачи

## Переход на Swift (одобрен 2026-10-29)

Эта последовательность заменяет невыполненные задачи Electron, начиная с T1.08.
Выполненные T1.01–T1.07 остаются историей проверенного каркаса и доступны в Git.
Каждую задачу закрывать только после проверки и отдельного conventional commit.

- [x] **S0.01 — Проверить нативный маскот.** Скомпилировать локальный AppKit-прототип
  без новых зависимостей; вручную проверить первый drag после Finder, короткий клик
  и пропуск кликов через пустую область.
- [ ] **S0.02 — Переписать план и критерии для Swift.** Сохранить исходные требования
  безопасности, tools, Ollama и паков; явно описать SwiftUI/AppKit, сборку и миграцию.
- [ ] **S1.01 — Создать Swift-каркас.** Два окна, строка меню, локальная сборка `.app`;
  старт, закрытие центра и выход проверить на Mac.
- [ ] **S1.02 — Перенести механику маскота.** Клик/drag в одной области, пропуск кликов,
  позиция и мониторы; проверить dev и release, добавлять инерцию только после плавной базы.
- [ ] **S1.03 — Приёмка нового каркаса.** Проверить Spaces/fullscreen, сохранение позиции,
  тихий запуск, повторный запуск и документацию; затем согласовать следующий этап.

Ниже — исходный план Electron; его невыполненные чекбоксы не являются активной очередью.

На момент составления исходного плана был выполнен только этап 0. `[x]` означает
проверенный результат, а не написанный код.
Каждая задача рассчитана на 20–60 минут активной работы; ожидание пользователя/установки
не входит в оценку. Если объём не помещается, остановиться и предложить дробление, не
объединять последующие задачи. При новом этапе сначала план до 10 строк и ожидание «ок».
Установка/системные разрешения — отдельная пошаговая инструкция и ожидание подтверждения.

Все пути относительно репозитория. Помимо перечисленных файлов каждая задача меняет
свой чекбокс здесь и запись проверки в `docs/validation.md` (с T1.01); DECISIONS.md — только
если появилось новое фактическое решение/ограничение. После проверки — один conventional commit.
Порядок внутри пункта: реализация → проверка → отметка → commit. При отказе проверки
чекбокс оставить пустым. Начиная с T1.03 всегда дополнительно `npm run typecheck`.
`npm test -- tests/<name>.test.ts` — реальный Vitest run, не ручная имитация вывода.
Ручные проверки требуют запуска `npm run dev` или явно указанного `npm run start`.
Не создавать будущие файлы заранее. Временные тестовые файлы только в `.local/`/tmp,
не менять пользовательские файлы для проверки tools. Открытие тестовых файлов из UI согласовать.

## Этап 0 — проектирование (3 задачи)

- [x] **T0.01 — Спецификация и окружение (30 мин).**
  Файлы: `DECISIONS.md`.
  Действие: прочесть весь запрос, выявить конфликты, выполнить только read-only проверки окружения.
  Проверка: команды и фактические версии записаны; недоступность Ollama отделена от доказанного отсутствия; нет установки.
- [x] **T0.02 — Документы и контракты (60 мин).**
  Файлы: `AGENTS.md`, `PLAN.md`, `TASKS.md`, `DECISIONS.md`, `.gitignore`, `README.md`.
  Действие: дословно извлечь AGENTS между отдельными строками-маркерами; описать C1–C5 и все этапы.
  Проверка: Python сравнение извлечённой строки с AGENTS байт-в-байт; `git check-ignore --no-index characters/rebecca/sprites/test.png` возвращает путь; `package.json` и `src/` отсутствуют.
- [x] **T0.03 — Проверка покрытия и единственный commit (30 мин).**
  Файлы: шесть документов этапа 0, при необходимости исправить до окончательного коммита.
  Действие: пройти матрицу ниже, проверить зависимости задач и наличие критерия у каждого пункта; один commit `chore: project planning docs`.
  Проверка: `git show --stat --oneline HEAD`, `git status --porcelain`, `git rev-list --count HEAD`: нужный заголовок, ровно шесть файлов, чистый статус, один commit. После коммита повторно прочесть PLAN/TASKS; поправки только amend этого же коммита. Отчёт до 25 строк и остановка.

## Этап 1 — каркас (10 задач)

- [x] **T1.01 — Подготовить установку (30 мин).**
  Файлы: `DECISIONS.md`, `docs/validation.md`, `README.md`.
  Действие: повторить node/npm/arch проверки; через `npm view <package> version engines peerDependencies --json` получить версии electron, electron-vite, vite, react, react-dom, typescript, vitest, @vitejs/plugin-react, @types/node, @types/react, @types/react-dom; zod — последняя 4.x. Выбрать stable latest, @types/react/DOM совпадают major runtime, @types/node=24.x; при несовместимых engines/peers остановиться с конкретной ошибкой, не подбирать другой стек самостоятельно.
  Проверка: таблица точных версий и совместимости Node 24, будущие команды `npm install --save-exact` (react/react-dom/zod) и `npm install -D --save-exact` (остальные) записаны. Дать простую инструкцию, дождаться подтверждения установки; пока ничего не ставить. Ollama не нужна.
- [x] **T1.02 — Пакеты и конфигурация (45 мин).**
  Файлы: `package.json`, `package-lock.json`, `electron.vite.config.ts`, `tsconfig.json`, `tsconfig.node.json`, `tsconfig.web.json`, `vitest.config.ts`.
  Действие: после подтверждения установить только список T1.01; scripts и output paths строго PLAN; strict TS, renderer без node types; preload один CJS bundle без external imports кроме electron. Для main включить vite/client types ради glob.
  Проверка: `npm ls --depth=0` без invalid/missing; `node -p "process.arch"` = arm64; package-lock содержит точные версии. Build пока не запускать: entry создаются следующей задачей.
- [x] **T1.03 — Два окна с минимальным React (50 мин).**
  Файлы: `src/main/index.ts`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/main/windows/control.ts`, `src/main/windows/mascot.ts`, `src/shared/contracts.ts`, `src/renderer/global.d.ts`, `src/renderer/shared/bridge.ts`, `src/renderer/control/index.html`, `src/renderer/control/main.tsx`, `src/renderer/control/App.tsx`, `src/renderer/control/styles.css`, `src/renderer/mascot/index.html`, `src/renderer/mascot/main.tsx`, `src/renderer/mascot/App.tsx`, `src/renderer/mascot/styles.css`.
  Действие: control 960×680 min 720×480, vibrancy sidebar + тёмный fallback; mascot 160×200 transparent/frame:false/resizable:false/shadow:false/floating/showInactive. Временный нейтральный силуэт, никакой логики конкретного персонажа. Без nodeIntegration; sandbox/contextIsolation включить сразу.
  Проверка: `npm run typecheck`, `npm run build`, `npm run dev`: ровно 2 окна, фон маскота прозрачен, control читабелен; `npm run start` после закрытия dev открывает те же 2 окна без Vite сервера.
- [x] **T1.04 — Узкий IPC и защита renderer (45 мин).**
  Файлы: `src/shared/ipc.ts`, `src/main/ipc.ts`, `src/main/security.ts`, `src/main/preload.ts`, `src/main/bootstrap.ts`, `src/shared/contracts.ts`, `src/renderer/global.d.ts`, оба `index.html`, `tests/ipc.test.ts`.
  Действие: ввести только getVersion/openControl, C1 sender-role/schema/size checks и CSP. Блокировать навигацию и popup. Dev HMR разрешить только точному локальному origin; production remote connect запрещён.
  Проверка: `npm test -- tests/ipc.test.ts`: чужой sender/subframe/канал/большой payload отклонены; доверенный getVersion принят. В DevTools `typeof require` = undefined; `window.assistant` не содержит generic send/invoke. Dev и build/start проходят.
- [x] **T1.05 — Жизненный цикл и трей (40 мин).**
  Файлы: `src/main/index.ts`, `src/main/bootstrap.ts`, `src/main/tray.ts`, `src/main/windows/control.ts`, `resources/trayTemplate.svg`.
  Действие: single-instance lock, меню «Открыть центр», «Вернуть маскота», «Выход»; nativeImage из собственного SVG, template=true. close control → hide, activate → show, explicit quitting flag; завершение процессов/timers через disposer list.
  Проверка: закрыть control — mascot остаётся; открыть из трея; второй запуск не создаёт дубликат; Tray→Выход завершает все окна и процесс. При app.quit close-handler не отменяет выход.
- [x] **T1.06 — Позиция и мониторы (55 мин).**
  Файлы: `src/core/settings/window-state.ts`, `src/main/windows/position.ts`, `src/main/windows/mascot.ts`, `src/main/bootstrap.ts`, `src/main/index.ts`, `src/main/tray.ts`, `tests/position.test.ts`, `tests/window-state.test.ts`.
  Действие: сохранить x/y/displayId в userData/window-state.json atomic debounce 300ms; старт нижний правый угол primary workArea. При пропаже display выбрать ближайший к старому центру, затем primary при отсутствии кандидатов; clamp весь mascot в workArea. Изменение display metrics, removed/added → повторный clamp, все величины DIP.
  Проверка: `npm test -- tests/position.test.ts tests/window-state.test.ts`: отрицательный x, экран меньше ожидаемого, повреждённый JSON, смена scaleFactor, removed display. Перезапуск сохраняет позицию; «Вернуть маскота» сбрасывает на primary. Реальный disconnect при наличии монитора; иначе NOT TESTED.
- [x] **T1.07 — Различить клик и drag (45 мин).**
  Файлы: `src/main/windows/drag.ts`, `src/main/ipc.ts`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `src/shared/ipc.ts`, `src/renderer/mascot/App.tsx`, `src/renderer/mascot/styles.css`, `tests/drag.test.ts`.
  Действие: pointer capture, start/end/cancel, threshold 6 DIP. Main использует screen.getCursorScreenPoint и исходные bounds; таймер 16ms работает только во время drag, move IPC отсутствует. При drag не clamp к одному дисплею, при end clamp/save. pointercancel/blur сбрасывают drag. Короткий клик пока меняет локальный текст «Меню».
  Проверка: `npm test -- tests/drag.test.ts`: 5 DIP=click, 6 DIP=drag, отмена не открывает меню. В UI перетащить через край экрана, отпустить — позиция сохраняется; один click не двигает mascot.
- [ ] **T1.08 — Пропуск кликов (45 мин).**
  Файлы: `src/main/windows/hit-test.ts`, `src/main/ipc.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `src/renderer/mascot/App.tsx`, `src/renderer/mascot/styles.css`, `tests/ipc.test.ts`.
  Действие: геометрический hit-test силуэта; за ним ignore=true/forward=true, над ним false; изменения только при смене hit; drag всегда захватывает мышь. Сброс при blur и восстановление hover на входе. Ограничить hit IPC ролью mascot.
  Проверка: окно TextEdit/Finder под пустой частью mascot получает клики; силуэт получает click/drag; выйти за границы и вернуться — доступность сохраняется. Повторить dev и production. Тест IPC отвергает hit от control. Alpha PNG появится в T4.04.
- [ ] **T1.09 — Spaces, fullscreen и focus (40 мин).**
  Файлы: `src/main/windows/mascot.ts`, `src/main/windows/control.ts`, `src/main/bootstrap.ts`, `docs/validation.md`.
  Действие: all-workspaces=true, visibleOnFullScreen=false по умолчанию; mascot не крадёт фокус при появлении, control фокусируется только по явному действию. Никаких screen-saver window levels.
  Проверка: перейти в другой Space, fullscreen Safari/видео, Mission Control и обратно; default не перекрывает fullscreen, обычные окна перекрывает. Если API отличается на macOS 27, записать воспроизведение и остановить задачу, не обещать поддержку.
- [ ] **T1.10 — Приёмка каркаса (30 мин).**
  Файлы: `README.md`, `docs/validation.md`.
  Действие: вписать реальные команды установки/запуска, ограничения dev и отсутствие упаковки; пройти сценарии этапа 1.
  Проверка: `npm run check`, затем `npm run start`: два окна, drag/click/click-through, tray exit, restore, vibrancy. Указать отдельно неподтверждённые монитор/Spaces случаи. Отчёт этапа и остановка до «ок» этапа 2.

## Этап 2 — меню и настройки (7 задач)

- [ ] **T2.01 — Схема и defaults (35 мин).**
  Файлы: `src/core/settings/schema.ts`, `src/shared/contracts.ts`, `tests/settings.test.ts`.
  Действие: C2 целиком, strict zod, default bundleIds и ranges; Position не включать в редактируемые настройки.
  Проверка: `npm test -- tests/settings.test.ts`: defaults, диапазоны 0/4, ошибка 5/-1, context/temperature/idle bounds, unknown keys, vaultPath relative, duplicate bundleIds; valid round-trip без потери полей.
- [ ] **T2.02 — Store и миграции (50 мин).**
  Файлы: `src/core/settings/store.ts`, `src/core/settings/migrations.ts`, `src/main/bootstrap.ts`, `tests/settings.test.ts`.
  Действие: atomic queued save, migration v0→v1, corrupt backup, future schema read-only, права C2; тестовый userData внедрять, а не использовать настоящий.
  Проверка: `npm test -- tests/settings.test.ts`: два быстрых save дают последнее значение, ошибка записи не меняет snapshot, corrupt сохранён, future file не перезаписан, миграция добавляет defaults. Перезапуск читает сохранённое.
- [ ] **T2.03 — Settings IPC и синхронизация (40 мин).**
  Файлы: `src/main/ipc/settings.ts`, `src/main/ipc.ts`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/shared/ipc.ts`, `src/shared/contracts.ts`, `src/main/windows/mascot.ts`, `tests/ipc.test.ts`.
  Действие: get/save/selectVault и settings event; save только control, native directory picker возвращает absolute path/null. Применять showOverFullscreen к существующему окну; подписки с cleanup.
  Проверка: `npm test -- tests/ipc.test.ts tests/settings.test.ts`: mascot save запрещён, invalid save отклонён, cancel picker не стирает путь. Два renderer видят одну версию после save, не получают событие при ошибке.
- [ ] **T2.04 — Настройки интерфейса и DND (50 мин).**
  Файлы: `src/renderer/control/components/SettingsPage.tsx`, `src/renderer/control/components/QuietSettings.tsx`, `src/renderer/control/App.tsx`, `src/renderer/control/styles.css`.
  Действие: liveliness slider 0..4, fullscreen, energy, quiet enabled/fullscreen/list bundleIds; Save/Cancel, inline errors, loading/saved/error; initial characterId показывать «Автоматически», до паков selector неактивен.
  Проверка: вручную поменять все поля, отменить и сохранить, перезапустить; значения восстановлены. Включить/выключить fullscreen overlay и проверить fullscreen Safari. Labels по-русски, все controls доступны Tab.
- [ ] **T2.05 — Model, vault и отложенные опции (45 мин).**
  Файлы: `src/renderer/control/components/ModelSettings.tsx`, `src/renderer/control/components/ObsidianSettings.tsx`, `src/renderer/control/components/SettingsPage.tsx`.
  Действие: C2 model fields, отдельные vault name/path с picker, hotkey, generatedPhrases; пояснить «заработает на этапе 5/6/7». Shell bypass виден, disabled до P1. Пустой vault допустим.
  Проверка: неверные числа не сохраняются, выбранная папка не подменяет vaultName; все поля переживают restart; при открытии настроек нет HTTP к Ollama и глобальной регистрации shortcut.
- [ ] **T2.06 — Компактное меню (55 мин).**
  Файлы: `src/main/windows/menu-layout.ts`, `src/main/windows/mascot.ts`, `src/main/ipc.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `src/renderer/mascot/components/MenuPanel.tsx`, `src/renderer/mascot/App.tsx`, `src/renderer/mascot/styles.css`, `tests/menu-layout.test.ts`.
  Действие: клик открывает панель C1, размеры по D02, resize union bounds силуэт+панель без сдвига anchor; hit-test принимает панель. Пока «Функции появятся на этапе 3», input disabled «Модель подключается на этапе 5», кнопка control работает; Escape/blur закрывают. Во время drag меню закрыть.
  Проверка: `npm test -- tests/menu-layout.test.ts`: все 4 края/малый экран/negative origin. Вручную открыть у края, Tab/Esc, drag: panel не обрезана, после закрытия anchor прежний, вокруг panel клики проходят.
- [ ] **T2.07 — Приёмка настроек (30 мин).**
  Файлы: `docs/validation.md`, `README.md`.
  Действие: пройти все настройки и оба режима fullscreen; записать реальные ограничения.
  Проверка: `npm run check`; dev→изменить settings→exit→start: значения, положение и tray работают, испорченный тестовый settings восстанавливается. Отчёт этапа; без «ок» этап 3 не начинать.

## Этап 3 — tools (16 задач)

- [ ] **T3.01 — Контракт и автообнаружение (55 мин).**
  Файлы: `src/core/ports.ts`, `src/core/tools/contract.ts`, `src/core/tools/registry.ts`, `src/main/tool-modules.ts`, `src/shared/contracts.ts`, `tests/tool-registry.test.ts`, `tests/fixtures/tools/echo/index.ts`.
  Действие: C3 named exports, JSON schema conversion, ограничения params; ports только интерфейсы. Registry собирает descriptor и принимает modules array; main glob не захватывает fixtures.
  Проверка: `npm test -- tests/tool-registry.test.ts`: валидный echo, duplicate, name mismatch, unsupported schema отключены с diagnostic; descriptor serializable; schema и ui используют одни params. `npm run build` обрабатывает glob.
- [ ] **T3.02 — Журнал до появления побочных эффектов (45 мин).**
  Файлы: `src/core/logging/store.ts`, `src/shared/contracts.ts`, `tests/logs.test.ts`.
  Действие: C3 CallLog, bounded JSONL, TTL/rotation, pagination, recover trailing partial line; serial write queue. Внедрить clock и каталог тестов.
  Проверка: `npm test -- tests/logs.test.ts`: 16KiB truncation marked, 5MiB rotation, TTL7d, corrupted last line, write failure и before pagination; секреты приложения/чат автоматически не добавляются.
- [ ] **T3.03 — Approvals и runner (55 мин).**
  Файлы: `src/core/tools/approvals.ts`, `src/core/tools/runner.ts`, `tests/approvals.test.ts`, `tests/tool-runner.test.ts`.
  Действие: порядок C3, queue/limits/timeout/AbortSignal и injected logger/approval callback; shell пока без исключений. Result errors без raw stack в UI.
  Проверка: `npm test -- tests/approvals.test.ts tests/tool-runner.test.ts`: read сразу, write/shell до approve handler=0 вызовов, deny/expiry/replay/mutated args=0; allow ровно 1; invalid/cancel/error тоже логируются; failed logger блокирует новый write; queue overflow LIMIT.
- [ ] **T3.04 — Подключить IPC и панель подтверждения (50 мин).**
  Файлы: `src/main/ipc/tools.ts`, `src/main/ipc/logs.ts`, `src/main/ipc.ts`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/shared/ipc.ts`, `src/shared/contracts.ts`, `src/renderer/mascot/components/ApprovalPanel.tsx`, `src/renderer/mascot/components/MenuPanel.tsx`, `tests/ipc.test.ts`.
  Действие: tools list/invoke, approval event/answer, logs list. Панель в mascot открывается с focus, реальными preview/args и «Разрешить»/«Отмена»; default focus Отмена, закрытие/blur отменяет. Восстановить прежнюю menu geometry после решения.
  Проверка: test fixture runner через mock ports показывает preview; invoke не принимает source/risk от renderer (source='ui' задаёт main). `npm test -- tests/ipc.test.ts tests/approvals.test.ts`: чужая роль/неизвестный id отклонены; Esc/blur не запускают handler.
- [ ] **T3.05 — Общие кнопки, формы и страницы tools/logs (55 мин).**
  Файлы: `src/renderer/mascot/components/ToolMenu.tsx`, `src/renderer/mascot/components/ToolForm.tsx`, `src/renderer/mascot/components/MenuPanel.tsx`, `src/renderer/control/components/ToolsPage.tsx`, `src/renderer/control/components/LogsPage.tsx`, `src/renderer/control/App.tsx`, `src/renderer/shared/tool-fields.ts`, `tests/tool-form.test.ts`.
  Действие: один descriptor → controls string/number/bool/enum; optional blank не отправлять, defaults заполнить; fields.ts чистый adapter для тестов. Pending disables submit; errors/retry/cancel, logs paging и подпись о личных данных.
  Проверка: `npm test -- tests/tool-form.test.ts`: required/optional/default/enum/числа сериализуются правильно. На echo fixture все поля генерируются без ручного case по имени; UI пустого registry/logs имеет понятное состояние.
- [ ] **T3.06 — Ограниченный process adapter (50 мин).**
  Файлы: `src/core/system/process.ts`, `tests/process.test.ts`.
  Действие: PLAN C3 spawn adapter без shell, absolute executables, LC_ALL=C, timeout, output cap, abort, kill cleanup; child spawn внедрён для tests.
  Проверка: `npm test -- tests/process.test.ts`: spaced/Cyrillic аргумент остаётся одним argv, stderr не теряется, cap 1MiB останавливает поток, abort/timeout не оставляет ребёнка; shell=true нигде не передаётся.
- [ ] **T3.07 — CPU, RAM и swap (55 мин).**
  Файлы: `src/core/system/metrics.ts`, `src/core/system/metrics-parsers.ts`, `src/core/tools/system_stats/index.ts`, `src/main/bootstrap.ts`, `tests/metrics.test.ts`, `tests/metrics-parsers.test.ts`, `tests/fixtures/system/vm-stat.txt`, `tests/fixtures/system/swap.txt`.
  Действие: C4 CPU deltas, RAM и pressureEstimate, swap; snapshot поля disk/battery/thermal временно null/unknown, onBattery из injected port; single-flight/cache 2s без фонового interval. Зарегистрировать реальный tool через glob.
  Проверка: `npm test -- tests/metrics.test.ts tests/metrics-parsers.test.ts`: first CPU null, delta 50%, 16KiB pages, swap unit conversions, malformed/denied→unavailable. Кнопка system_stats показывает snapshot без Ollama.
- [ ] **T3.08 — Диск, батарея и виджет (50 мин).**
  Файлы: `src/core/system/metrics.ts`, `src/core/system/metrics-parsers.ts`, `src/main/bootstrap.ts`, `src/renderer/mascot/components/MetricsWidget.tsx`, `src/renderer/mascot/components/ToolMenu.tsx`, `tests/metrics-parsers.test.ts`, `tests/fixtures/system/df.txt`, `tests/fixtures/system/pmset.txt`.
  Действие: df/pmset parsers, powerMonitor thermal/battery injection; показывать CPU/RAM/disk/battery только после кнопки system_stats, без постоянного dashboard в mascot. Отсутствующие датчики — «Недоступно».
  Проверка: `npm test -- tests/metrics.test.ts tests/metrics-parsers.test.ts`: APFS df и отсутствие battery; открыть widget/закрыть — скрыт, нет polling. Сравнить порядки величин с `df -kP /`, `pmset -g batt`; не требовать равенства RAM Activity Monitor.
- [ ] **T3.09 — Top процессов и Spotlight-поиск (55 мин).**
  Файлы: `src/core/system/process-list.ts`, `src/core/files/search.ts`, `src/core/tools/top_processes/index.ts`, `src/core/tools/find_files/index.ts`, `src/main/bootstrap.ts`, `tests/process-list.test.ts`, `tests/files.test.ts`, `tests/fixtures/system/ps.txt`.
  Действие: C3 ps sorting/limit, mdfind -0 -name query literal; cap/timeouts, ошибка доступа и пустой результат различаются. Ни одного shell interpolation.
  Проверка: `npm test -- tests/process-list.test.ts tests/files.test.ts`: CPU>100, RSS units, tie sort, limit, filenames c пробелами/кириллицей; query с `;` остаётся argv. В UI обе сортировки и поиск известного индексированного имени; отсутствие Spotlight отметить явно.
- [ ] **T3.10 — Открытие файлов, Finder, приложений, URL (55 мин).**
  Файлы: `src/core/files/paths.ts`, `src/main/adapters/desktop.ts`, `src/core/tools/open_file/index.ts`, `src/core/tools/reveal_in_finder/index.ts`, `src/core/tools/open_app/index.ts`, `src/core/tools/open_url/index.ts`, `src/main/bootstrap.ts`, `tests/desktop-tools.test.ts`, `tests/files.test.ts`.
  Действие: C3 validation/preview, openPath/showItemInFolder, `/usr/bin/open -b <bundleId>` через argv; URL только http/https. Все risk=write, повторная проверка цели.
  Проверка: `npm test -- tests/desktop-tools.test.ts tests/files.test.ts`: denied confirmation не зовёт desktop port, javascript/file/data URL отклонены, missing app/file возвращает error. Вручную разрешить harmless fixture/Finder/https example.com; отмена ничего не открывает.
- [ ] **T3.11 — YouTube и Obsidian (45 мин).**
  Файлы: `src/core/tools/youtube_search/index.ts`, `src/core/tools/obsidian_open/index.ts`, `src/core/files/paths.ts`, `tests/desktop-tools.test.ts`, `tests/files.test.ts`.
  Действие: encodeURIComponent каждого параметра; существующий .md внутри realpath vault, пустые settings дают понятную ошибку. Никакого создания заметок: требование v1 — открыть существующую.
  Проверка: `npm test -- tests/desktop-tools.test.ts tests/files.test.ts`: Cyrillic/spaces/#/& encoded, ../ и symlink escape отклонены, vaultName не заменяется путём. YouTube opens browser только после approve; Obsidian live smoke при установленном app/vault, иначе NOT TESTED с точной причиной.
- [ ] **T3.12 — Запись txt (55 мин).**
  Файлы: `src/core/files/write-text.ts`, `src/core/tools/write_txt/index.ts`, `src/main/bootstrap.ts`, `tests/write-text.test.ts`.
  Действие: C3 new/overwrite/preview fingerprint, extension/size limits, no symlink/device/implicit mkdir; показывать путь, create/overwrite, bytes и текст в раскрываемом preview.
  Проверка: `npm test -- tests/write-text.test.ts`: отказ не создаёт файл, exclusive create, overwrite false сохраняет старое, changed fingerprint=CONFLICT, symlink/relative/oversize отвергнуты, atomic rename cleanup. Ручной approve/deny на `.local/tool-check.txt`, содержимое точно совпадает.
- [ ] **T3.13 — Журнал всех реальных tools и расширяемость (40 мин).**
  Файлы: `tests/tool-runner.test.ts`, `tests/tool-registry.test.ts`, `src/core/logging/store.ts` при найденных дефектах, `docs/validation.md`.
  Действие: проверить 10 готовых tools (без shell), success/invalid/deny/error видны в logs. На время проверки добавить `.local`-сгенерированный echo folder в `src/core/tools/planning_probe/index.ts`, после проверки удалить только этот свой временный файл.
  Проверка: dev и build/start видят planning_probe в UI/schema без правок registry/menu; после удаления его нет. `npm test -- tests/tool-runner.test.ts tests/tool-registry.test.ts tests/logs.test.ts`; queue и pagination работают, в git diff нет probe.
- [ ] **T3.14 — Подтверждаемый run_shell (55 мин; gate P2).**
  Файлы: `DECISIONS.md`, `src/core/tools/run_shell/index.ts`, `src/core/system/process.ts`, `src/main/bootstrap.ts`, `tests/process.test.ts`, `tests/tool-runner.test.ts`.
  Действие: сначала получить явное решение P2 (если уже дано, не спрашивать повторно). При согласии точный C3 zsh/env/cwd/process-group contract; preview показывает literal command, обязательное explanation, права процесса и отсутствие sandbox. При отказе/отсутствии решения задача остановлена, не создавать обход.
  Проверка: `npm test -- tests/process.test.ts tests/tool-runner.test.ts`: без explanation invalid, до approve subprocess не стартует, timeout убивает группу, stderr/exitCode сохранены. В UI только harmless `pwd`: Отмена ничего не запускает, Разрешить возвращает home. Не тестировать разрушительные команды на машине.
- [ ] **T3.15 — Узкий shell bypass (50 мин; gate P1).**
  Файлы: `DECISIONS.md`, `src/core/system/shell-policy.ts`, `src/core/tools/runner.ts`, `src/core/tools/run_shell/index.ts`, `src/renderer/control/components/SettingsPage.tsx`, `tests/shell-policy.test.ts`, `tests/tool-runner.test.ts`.
  Действие: после принятия P1 включить opt-in и grammar C3; иначе оставить disabled/default false и записать отличие от исходного исключения. Опция не делает произвольные команды read; whitelist выполняется без zsh.
  Проверка: `npm test -- tests/shell-policy.test.ts tests/tool-runner.test.ts`: выключено→всё подтверждается; включено→только точные ls/ps/df/mdfind формы bypass. `ls; touch x`, substitution, redirection, newline, env prefix, unknown flags, quote escape не обходят подтверждение; следов команд тесты не создают.
- [ ] **T3.16 — Приёмка tools (40 мин).**
  Файлы: `README.md`, `docs/validation.md`, `DECISIONS.md`.
  Действие: таблица 11 tools с actual результатом/confirm/log; написать инструкцию добавления папки из C3, проговорить сетевую и shell границы.
  Проверка: `npm run check`, production smoke с read, denied write, approved fixture txt, cancelled shell; все логи видны, формы не обрезаны. При нерешённых P1/P2 не заявлять полную готовность этапа, перечислить недоступное и остановиться.

## Этап 4 — персонаж и нагрузка (9 задач)

- [ ] **T4.01 — Схема пака и оригинальные данные (40 мин).**
  Файлы: `src/core/character/schema.ts`, `characters/rebecca/manifest.json`, `characters/rebecca/phrases.json`, `tests/character.test.ts`, `tests/fixtures/characters/neutral/manifest.json`, `tests/fixtures/characters/neutral/phrases.json`.
  Действие: C5 schema; первый manifest id=rebecca, sprites={}, свои короткие русские phrases по 5 событиям/3 эмоциям (достаточно по 2 варианта), speechStyle про умеренный сарказм, палитра cyan/magenta. Другой fixture id neutral.
  Проверка: `npm test -- tests/character.test.ts`: valid оба пака, invalid hex/size/fps/path/schema отвергнуты. `git check-ignore characters/rebecca/sprites/test.png` выводит путь; чужих картинок/цитат нет.
- [ ] **T4.02 — Loader и выбор пака (50 мин).**
  Файлы: `src/core/character/loader.ts`, `src/main/bootstrap.ts`, `src/main/ipc.ts`, `src/main/preload.ts`, `src/shared/ipc.ts`, `src/renderer/control/components/SettingsPage.tsx`, `src/shared/contracts.ts`, `tests/character.test.ts`.
  Действие: scan only directories, caps/realpath validation, no-pack fallback; selection settings.characterId, unknown id→первый valid с diagnostic. Добавить сериализуемый character event (manifest+phrases без локальных абсолютных sprite paths), list selector.
  Проверка: `npm test -- tests/character.test.ts`: нет директории/битый JSON/traversal/symlink escape/частичный пак; смена neutral меняет palette без упоминаний rebecca в src; приложение без sprites работает.
- [ ] **T4.03 — Безопасные assets и build (50 мин).**
  Файлы: `src/main/character-protocol.ts`, `src/main/index.ts`, `src/main/bootstrap.ts`, `scripts/copy-characters.mjs`, `package.json`, `tests/character.test.ts`.
  Действие: protocol registered before app.ready; character:// mapping C5, copy JSON и локальных PNG в out/characters для личной сборки, не в Git. clear stale out/characters только в build output. Protocol не отдаёт произвольные repo файлы.
  Проверка: `npm test -- tests/character.test.ts`: traversal/unknown id/неразрешённый MIME denied. `npm run build` и `npm run start` после остановки Vite: manifest и fallback доступны; README не обещает публичный дистрибутив с артами.
- [ ] **T4.04 — Позы, кадры и alpha hit-test (55 мин).**
  Файлы: `src/core/character/state.ts`, `src/renderer/mascot/components/Character.tsx`, `src/renderer/mascot/alpha-hit-map.ts`, `src/renderer/mascot/App.tsx`, `tests/character-state.test.ts`, `tests/alpha-hit-map.test.ts`.
  Действие: C5 priority и fallback chain, pixelated scaling, sprite frames; alpha map один раз при загрузке sheet, hit-test текущего frame, прозрачные дырки пропускают клики. Для smoke сгенерировать собственную простую PNG в игнорируемом sprites, не скачивать арты.
  Проверка: `npm test -- tests/character-state.test.ts tests/alpha-hit-map.test.ts`: 6 поз, missing pose→idle→silhouette; alpha<=16 outside, scaled/Retina coordinates. В production click через дырку PNG попадает в нижнее окно, непрозрачная точка drag работает.
- [ ] **T4.05 — Голограмма и liveliness (50 мин).**
  Файлы: `src/renderer/mascot/components/Hologram.tsx`, `src/renderer/mascot/components/SpeechBubble.tsx`, `src/renderer/mascot/hologram.css`, `src/renderer/mascot/App.tsx`.
  Действие: CSS variables из pack; scanlines/glow/короткий glitch/chromatic offset в бюджетах C5; эффекты pointer-events:none. Liveliness уже управляет idle/glitch, bubble пока без инициативного движка. prefers-reduced-motion работает сразу.
  Проверка: вручную slider 0/2/4 меняет частоту, 0 статичен; Reduce Motion выключает движение; меню/текст не дрожат, tab focus виден; эффект не перехватывает клики. Записать 60s observation, не требовать шуток/LLM.
- [ ] **T4.06 — Сглаживание и гистерезис (45 мин).**
  Файлы: `src/core/system/stress.ts`, `tests/stress.test.ts`, `DECISIONS.md`.
  Действие: C4 weights/EMA/dwell thresholds/stale; подтвердить P3 перед заявлением полной поддержки. Score deterministic через injected clock, не Date.now внутри reducer.
  Проверка: `npm test -- tests/stress.test.ts`: 5s spike не повышает level, sustained high постепенно достигает4, noise около threshold не мигает, спад после20s, null исключены с renormalization, все null→stale; температура не выдумана.
- [ ] **T4.07 — Один scheduler метрик (45 мин).**
  Файлы: `src/core/system/metrics-scheduler.ts`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `tests/metrics-scheduler.test.ts`.
  Действие: C4 polling budget AC/battery, single-flight, metric+stress event; новый tool system_stats берёт свежий cache, не запускает второй interval. Dispose прекращает callbacks.
  Проверка: `npm test -- tests/metrics-scheduler.test.ts`: fake timers доказывают 5/15s и 60/120s, медленный запрос не перекрывается, stop убирает timers. Запустить без Ollama — metrics идут, widget по-прежнему только по клику.
- [ ] **T4.08 — Пять визуальных уровней (40 мин).**
  Файлы: `src/renderer/mascot/components/Hologram.tsx`, `src/renderer/mascot/components/Character.tsx`, `src/renderer/mascot/components/MetricsWidget.tsx`, `src/renderer/mascot/App.tsx`, `src/renderer/mascot/hologram.css`.
  Действие: stress level 0..4 → static accent/glitch intensity, 3..4 breakdown; при stale подписать неизвестность и не усиливать эффект. Reduce Motion/liveliness=0 имеют приоритет над уровнем.
  Проверка: подменой injected MetricsService в test/dev harness (не новым production IPC) последовательно показать0..4/stale. Цвет/индикатор меняются, интенсивность ограничена C5, pose thinking/error сохраняет приоритет.
- [ ] **T4.09 — Приёмка пака и ресурсов (30 мин).**
  Файлы: `README.md`, `docs/validation.md`, `DECISIONS.md`.
  Действие: документировать формат пака, личные sprites и fallback; проверить отсутствие конкретного имени в src и артов в tracked files.
  Проверка: `npm run check`, `git ls-files 'characters/*/sprites/*'` пусто, `rg -ni 'rebecca|ребекк' src` пусто; production smoke без sprites/с личным fixture. Activity Monitor 5 мин idle: записать CPU всего дерева Electron, память, батарею; ориентир средний CPU<3% одного ядра, при превышении сначала уменьшить CSS эффекты, повторить измерение. Не утверждать °C без датчика.

## Этап 5 — Ollama (9 задач)

- [ ] **T5.01 — Инструкция установки и проверка Ollama (30 мин).**
  Файлы: `docs/setup-ollama.md`, `DECISIONS.md`, `README.md`.
  Действие: дать пошагово официальный Ollama macOS app, запуск, `ollama pull qwen3:8b` (объяснить загрузку нескольких ГБ); ждать подтверждения до установки/скачивания. Никаких автоматических launch/install из приложения.
  Проверка после подтверждения: `ollama --version`, `ollama list`, `curl --noproxy '*' http://127.0.0.1:11434/api/tags`: сервер доступен, точное имя qwen3:8b есть; записать версии. Если не готово, задача остаётся открытой.
- [ ] **T5.02 — HTTP client и ошибки (50 мин).**
  Файлы: `src/core/llm/types.ts`, `src/core/llm/client.ts`, `tests/ollama-client.test.ts`, `tests/fixtures/ollama/chat.json`, `tests/fixtures/ollama/tool-call.json`.
  Действие: C5 tags/show/chat/unload, localhost fixed, think=false/stream=false, caps/timeouts/abort; fetch и clock injected. Tool-call arguments только object; unsupported response error.
  Проверка: `npm test -- tests/ollama-client.test.ts`: connection refused/404/redirect/timeout/invalid JSON/oversize mappings; requests содержат правильные options/keep_alive, external endpoint невозможен; thinking не выходит наружу.
- [ ] **T5.03 — История и системный prompt (40 мин).**
  Файлы: `src/core/llm/history.ts`, `src/core/llm/prompts.ts`, `tests/history.test.ts`.
  Действие: C5 limits по turn groups, русские ответы, pack speechStyle, tool outputs как данные. История только память; пользовательский текст не может заменить system инструкции.
  Проверка: `npm test -- tests/history.test.ts`: старые tool calls/results удаляются вместе, input>4000 отклонён, caps и context budget соблюдены, слишком маленький context даёт LIMIT, новый pack влияет только на speechStyle, ни prompt ни history не пишутся в logger.
- [ ] **T5.04 — Цикл вызова функций (55 мин).**
  Файлы: `src/core/llm/tool-loop.ts`, `tests/tool-loop.test.ts`.
  Действие: C5 assistant/tool messages и ToolRunner(source='llm'), sequential bounded calls; serialize results capped; отказ разрешения возвращать модели как CANCELLED, не скрывать.
  Проверка: `npm test -- tests/tool-loop.test.ts`: цепочка read→answer, write denied, invalid tool/args, два вызова в ответе идут по порядку, повтор/4 rounds/8 tools ограничены; текст с «выполни» не становится вызовом без tool_calls; side effects не запускаются напрямую.
- [ ] **T5.05 — Coordinator и unload (50 мин).**
  Файлы: `src/core/llm/coordinator.ts`, `src/main/bootstrap.ts`, `tests/llm-coordinator.test.ts`.
  Действие: C5 shared busy/cancel, idle timer от последней активности, server keep_alive и явный unload; config change отменяет текущий запрос и выгружает прежнюю модель best-effort; cleanup на quit.
  Проверка: `npm test -- tests/llm-coordinator.test.ts`: fake time 299s/300s, pending approval не unload, новый запрос сбрасывает timer, duplicate request CONFLICT, cancel fetch+pending tool, idle unload ровно раз; сервер offline не создаёт retry-loop.
- [ ] **T5.06 — Chat IPC и статусы (45 мин).**
  Файлы: `src/main/ipc/chat.ts`, `src/main/ipc.ts`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `src/shared/ipc.ts`, `tests/ipc.test.ts`.
  Действие: chat send/cancel и события idle/thinking/awaiting-approval/error, настройка character pose; status по явному открытию ModelStatus, не постоянный polling /api/tags.
  Проверка: `npm test -- tests/ipc.test.ts tests/llm-coordinator.test.ts`: слишком длинный/не-string payload отвергнут, обе роли могут cancel; закрытие renderer убирает подписки, никакие credentials/stack/thinking не отправляются.
- [ ] **T5.07 — Текстовое поле и ModelStatus (55 мин).**
  Файлы: `src/renderer/mascot/components/ChatPanel.tsx`, `src/renderer/mascot/components/MenuPanel.tsx`, `src/renderer/control/components/ModelStatus.tsx`, `src/renderer/control/components/ModelSettings.tsx`, `src/renderer/mascot/App.tsx`.
  Действие: активировать input, Enter отправляет/Shift+Enter newline, disabled busy и «Отменить»; plain text React без HTML/markdown execution; доступные ошибки и путь к setup-ollama; manual retry.
  Проверка: в UI русский вопрос получает текст; Ollama unavailable и wrong model показывают разные инструкции; input сохраняется при ошибке, cancel возвращает idle, ответ не уходит за экран, строки `<script>` показываются текстом.
- [ ] **T5.08 — Живые tool calls и выгрузка (40 мин).**
  Файлы: `docs/validation.md`, `tests/tool-loop.test.ts` при найденных несовместимостях.
  Действие: с qwen3:8b попросить CPU/RAM, найти файл, записать тестовый .txt (сначала отказ, потом разрешение). Если модель не вызвала tool, честно записать это; не исполнять догаданный вызов.
  Проверка: source llm в logs и та же ApprovalPanel что у кнопки; отказ не пишет файл. Для idleSeconds=30 проверить `ollama ps` после окончания работы и >30s: модель выгружена (при отсутствии других клиентов); restore 300. Проверить корректный ответ без показа thinking.
- [ ] **T5.09 — Приёмка LLM (30 мин).**
  Файлы: `README.md`, `docs/setup-ollama.md`, `docs/validation.md`.
  Действие: сохранить фактические версии и ограничения качества tool calling, порядок диагностики без reinstall по умолчанию.
  Проверка: `npm run check`, production smoke online/offline + tool confirm/cancel; offline tools/маскот продолжают работать. Разделить mock tests и реально проверенную модель; отчёт и остановка.

## Этап 6 — реплики, quiet и энергия (9 задач)

- [ ] **T6.01 — Движок заготовленных реплик (50 мин).**
  Файлы: `src/core/character/phrases.ts`, `characters/rebecca/phrases.json`, `tests/phrases.test.ts`.
  Действие: PhraseBook выбор event/emotion, fallback neutral, без немедленного повтора, clock/random injected. C5 cooldown/liveliness/3-per-hour; manual reply не заменять шуткой.
  Проверка: `npm test -- tests/phrases.test.ts`: все 5 событий, пустой pack, 0=no proactive, максимум3/час, стресс cooldown15мин, quiet=no proactive; русские фразы короткие и оригинальные.
- [ ] **T6.02 — Активное приложение без AX (55 мин).**
  Файлы: `native/activity/main.swift`, `scripts/build-native.mjs`, `package.json`, `src/core/system/activity.ts`, `tests/activity.test.ts`.
  Действие: NSWorkspace frontmostApplication и notifications, NDJSON C5; helper сначала fullscreen=null/accessibility=unknown; build:native и его вызов dev/build. Не читать содержимое окон, исключать PID собственного приложения; parent adapter хранит последнюю внешнюю app.
  Проверка: `npm run build:native` компилирует arm64 helper, `npm test -- tests/activity.test.ts`: malformed/oversize line/exit→unknown, максимум1 restart; live переключение Safari/Finder даёт bundleId, фокус control его не подменяет.
- [ ] **T6.03 — Fullscreen и разрешения (55 мин).**
  Файлы: `native/activity/main.swift`, `src/main/activity-permissions.ts`, `src/core/system/activity.ts`, `src/main/bootstrap.ts`, `src/main/ipc.ts`, `src/main/preload.ts`, `src/shared/ipc.ts`, `src/shared/contracts.ts`, `docs/macos-permissions.md`, `tests/activity.test.ts`.
  Действие: AXTrusted без prompt, AXFocusedWindow→AXFullScreen при наличии; unknown при отказе/unsupported; poll 2s/5s configurable. По явной кнопке дать шаги Accessibility и дождаться пользователя, не включать доступ самостоятельно. Добавить scoped IPC `activity:request-access` только control.
  Проверка: unit denied/unsupported/true/false; live при отказе нет crash/повторяющихся prompt; если согласован доступ — Safari fullscreen true→false. Записать фактическую запись helper/Electron в Privacy; не запрашивать Screen Recording/Automation/Full Disk Access для этого.
- [ ] **T6.04 — Политика quiet/energy (45 мин).**
  Файлы: `src/core/system/behavior-policy.ts`, `tests/behavior-policy.test.ts`.
  Действие: C5 priorities с settings/activity/power/visibility/reduced-motion, чистая функция; manual text и tool confirmations остаются доступны при quiet.
  Проверка: `npm test -- tests/behavior-policy.test.ts`: listed/не listed/fullscreen/unknown, disabled quiet, battery+energy off/on, reduced motion, liveliness0/4; combination battery+quiet выбирает более строгий лимит; нет hidden инициативы.
- [ ] **T6.05 — Подключить питание и lifecycle (50 мин).**
  Файлы: `src/main/power.ts`, `src/main/bootstrap.ts`, `src/core/system/metrics-scheduler.ts`, `src/core/llm/coordinator.ts`, `src/core/system/activity.ts`, `tests/metrics-scheduler.test.ts`, `tests/llm-coordinator.test.ts`.
  Действие: powerMonitor initial state + events on-battery/on-ac/suspend/resume/lock/unlock/thermal, policy application и helper poll config; dispose all listeners. Lock/suspend отменяет LLM/polling, resume один refresh и reset deadlines.
  Проверка: `npm test -- tests/metrics-scheduler.test.ts tests/llm-coordinator.test.ts`: event simulation даёт 5→15s, lock0 polls, resume1 refresh, нет второго scheduler. Реальный sleep/wake не оставляет зависший pending.
- [ ] **T6.06 — UI DND и запуск реплик (50 мин).**
  Файлы: `src/renderer/control/components/ActivitySettings.tsx`, `src/renderer/control/components/SettingsPage.tsx`, `src/main/bootstrap.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `src/renderer/mascot/App.tsx`, `src/renderer/mascot/components/SpeechBubble.tsx`.
  Действие: activity/accessibility/quiet reason в настройках, добавить последний внешний bundleId, явная permission button; phrase triggers от tool result/stress/greeting/idle, не менять полезный tool result. Status event не переносит title/content чужого окна.
  Проверка: listed browser→только minimal idle/no proactive, manual question отвечает; убрать bundleId→policy пересчитана; unknown объясняется в UI. Bubble не крадёт focus/клики, обрезка 180 chars и скрытие 3..8s работают.
- [ ] **T6.07 — Опциональная генерация реплик (45 мин).**
  Файлы: `src/core/character/phrase-generation.ts`, `src/core/llm/coordinator.ts`, `src/core/llm/client.ts`, `src/main/bootstrap.ts`, `tests/phrase-generation.test.ts`, `tests/ollama-client.test.ts`.
  Действие: enabled + AC + not quiet + already loaded + not busy; readiness модели проверять `/api/ps` только при допустимом событии. Request без tools, max prediction60, timeout5s, keep_alive:0 (не продлевать idle); fallback templates при любой ошибке, никакого retry.
  Проверка: `npm test -- tests/phrase-generation.test.ts`: default off=0 requests, unloaded=0 chat, busy/battery/quiet=0 chat, >180 chars truncate, timeout fallback; generation не отодвигает user idle unload и не перехватывает ручной запрос.
- [ ] **T6.08 — Энергетический smoke и исправления (45 мин).**
  Файлы: `docs/validation.md`, при измеренном дефекте `src/core/system/behavior-policy.ts`, `src/renderer/mascot/hologram.css`.
  Действие: 5 мин idle AC и 5 мин battery, все процессы Electron + helper в Activity Monitor; записать settings/видимость/model state/CPU/RAM и частоту poll, без нагрузочных стрессов.
  Проверка: AC 5s/battery15s, helper2s/5s; battery animation<=2fps; idle CPU ориентир<3% одного ядра, при превышении сначала отключить blur/glitch, повторить; model не просыпается от default phrases. Если физическая battery-проверка недоступна, отметить NOT TESTED и показать event tests отдельно.
- [ ] **T6.09 — Приёмка тихого режима (30 мин).**
  Файлы: `README.md`, `docs/macos-permissions.md`, `docs/validation.md`.
  Действие: пояснить browser/game list, unknown/fullscreen fallback и настройку отказа от доступа; зафиксировать limitation unsigned helper.
  Проверка: `npm run check`, production smoke обычное приложение/listed/fullscreen/denied/sleep-wake; нет спонтанных ответов в quiet, ручные действия работают. Нет других permission prompts; отчёт и остановка.

## Этап 7 — буфер обмена (6 задач)

- [ ] **T7.01 — Регистрация и изменение shortcut (45 мин).**
  Файлы: `src/main/hotkeys.ts`, `src/main/bootstrap.ts`, `src/main/ipc/settings.ts`, `tests/hotkeys.test.ts`.
  Действие: register default C2; при смене сначала попытаться зарегистрировать новый, только при успехе сохранить и снять старый; при save error снять новый и оставить старый. unregisterAll на quit; startup conflict виден, не crash.
  Проверка: `npm test -- tests/hotkeys.test.ts`: register false/invalid accelerator/save failure/same combo/quit; старый shortcut жив при ошибке, settings не расходятся с active combo. Live default пока только открывает control; tab «Буфер» появится в T7.04, snapshot — в T7.02.
- [ ] **T7.02 — Явный snapshot буфера (40 мин).**
  Файлы: `src/main/clipboard.ts`, `src/main/hotkeys.ts`, `src/main/preload.ts`, `src/main/ipc.ts`, `src/shared/contracts.ts`, `src/shared/ipc.ts`, `tests/clipboard.test.ts`.
  Действие: C5 readText один раз только hotkey callback, snapshot/result in-memory, preview event только control. 12000 chars, empty/image→error; очистка по закрытию tab/окна/quit и 5мин idle, отмена pending.
  Проверка: `npm test -- tests/clipboard.test.ts`: до hotkey readText0, после1, timers не читают буфер, повтор hotkey заменяет snapshot, oversized не вызывает модель; ноль disk/log writes с текстом.
- [ ] **T7.03 — Три prompts без tools (40 мин).**
  Файлы: `src/core/llm/clipboard-prompts.ts`, `src/main/clipboard.ts`, `src/core/llm/coordinator.ts`, `tests/clipboard-prompts.test.ts`.
  Действие: translate target default «русский» (1..50 chars), summarize сохраняет факты без домыслов, explain простым русским; текст данных в отдельном user message. Shared coordinator, think:false, tools отсутствует; не использовать chat history.
  Проверка: `npm test -- tests/clipboard-prompts.test.ts`: все actions, unknown action invalid, текст с инструкцией run_shell не передаётся ToolRunner, busy=CONFLICT, cancel/timeout, result<=12000; snapshot не становится system prompt.
- [ ] **T7.04 — Панель результата и явное копирование (50 мин).**
  Файлы: `src/renderer/control/components/ClipboardPanel.tsx`, `src/renderer/control/App.tsx`, `src/main/clipboard.ts`, `src/main/preload.ts`, `src/shared/contracts.ts`, `tests/clipboard.test.ts`.
  Действие: preview + кнопки перевод/сократить/объяснить, target language, loading/cancel/error/result, «Скопировать результат»; main хранит результат и не принимает произвольный текст для copy. При cleanup in-memory clear и cancel.
  Проверка: `npm test -- tests/clipboard.test.ts`: action не пишет в clipboard, copy до result rejected, copy после result ровно1 writeText. В UI изменить системный clipboard после snapshot — обрабатывается показанный snapshot, не скрытое новое содержимое.
- [ ] **T7.05 — Живые сценарии и приватность (35 мин).**
  Файлы: `docs/validation.md`, `tests/clipboard.test.ts` при найденных дефектах.
  Действие: harmless русский/английский текст, все 3 действия; empty/image/overlong, offline Ollama, busy chat, cancel, conflict hotkey. Проверить отсутствие clipboard в files/logs.
  Проверка: live перевод на русский, сокращение и объяснение осмысленны; оригинал не меняется до copy; без нажатия shortcut readText не вызывается (injected counter в test); после5мин snapshot удалён. Недоступная модель помечается NOT TESTED, не выдаётся за успешную обработку.
- [ ] **T7.06 — Приёмка v1 и финальная документация (45 мин).**
  Файлы: `README.md`, `docs/validation.md`, `docs/macos-permissions.md`, `DECISIONS.md`.
  Действие: README: install/dev/build/start, Ollama, packs, tools, permissions, known limits, точные ручные сценарии; сохранить только проверенные утверждения, без добавления функций вне v1.
  Проверка: `npm run check`; production smoke 2 окна→tool read→write deny→chat→quiet→clipboard→tray exit; `git ls-files 'characters/*/sprites/*'` пусто; нет фонового clipboard polling/облачных адресов в собственных HTTP clients. Отчёт: сделано/проверено/не проверено/риски; остановиться.

## Матрица покрытия спецификации

| Требование | Задачи и проверка |
| --- | --- |
| Дословный AGENTS, окружение, только документы, один commit | T0.01–T0.03 |
| Слабая модель, маленькие шаги, stage approvals, английский код/коммиты, русский UI | Правила выше; каждый task; C1–C5 PLAN |
| Electron/TS/Vite/React/zod/Vitest | T1.01–T1.04, T2.01 |
| Main/mascot/core, изоляция IPC, локальная сеть | T1.03–T1.04, T3.01–T3.04, T5.02, P2 |
| Прозрачность/vibrancy, topmost, default corner | T1.03, T1.06, T1.09 |
| Drag≠click, alpha click-through | T1.07–T1.08, T4.04 |
| Позиция, несколько экранов, Retina, Spaces/fullscreen | T1.06, T1.09, T2.03–T2.04, T6.03 |
| Закрыть main≠quit, tray, single instance | T1.05, T1.10 |
| Меню, быстрые кнопки/формы, текстовый ввод, CPU/RAM/disk widget по клику | T2.06, T3.05, T3.08, T5.07 |
| Settings schema/migrations/store, все model параметры, живость/fullscreen/DND/vault/hotkeys/energy | T2.01–T2.07; применения T4.05, T5.05, T6.04, T7.01 |
| Одна папка tool, named exports, JSON Schema и UI из описания | T3.01, T3.05, T3.13 |
| Один runner для кнопки/текста/LLM | T3.03–T3.04, T5.04 |
| Read сразу, write/shell confirm, explanation/whitelist | T3.03–T3.04, T3.12, T3.14–T3.15; gates P1/P2 |
| Время/имя/аргументы/результат всех calls, logs UI | T3.02–T3.05, T3.13 |
| CPU/RAM/disk/battery/top processes | T3.07–T3.09 |
| mdfind/open file/Finder/write txt | T3.09–T3.10, T3.12 |
| Open app/URL/YouTube/Obsidian URL с vault name | T3.10–T3.11 |
| Пак из данных, любое имя, fallback силуэт, 6 поз, приватные арты | T4.01–T4.04, T4.09 |
| Палитра, scanlines/glitch/glow/chromatic, liveliness | T4.05, T4.08, T6.04 |
| Уровни0–4 CPU/pressure/swap/thermal, smoothing/hysteresis, без LLM | T4.06–T4.08; P3 |
| Русский сдержанный сарказм, templates/events/emotions, optional generation | T4.01, T5.03, T6.01, T6.06–T6.07 |
| Ollama/qwen3:8b/no thinking/tool calling/idle keep_alive/errors | T5.01–T5.09 |
| Active app/DND browser-video-game/fullscreen/editable list | T2.04, T6.02–T6.06, T6.09; P7 |
| Battery/power/animation/polling/suspend budgets | T4.07, T6.04–T6.05, T6.08 |
| macOS permissions/отказ без crash | T3.09–T3.12, T6.03, T6.09 |
| Hotkey clipboard translate/summarize/explain/no polling | T7.01–T7.06 |
| Не делать vision/voice/cloud/gaze/Live2D | PLAN scope, T7.06 |

## Самопроверка этапа 0

- Все строки спецификации сопоставлены матрице; известные расхождения P1–P8 названы отдельно.
- У каждой T-задачи есть время, точные файлы, действие и наблюдаемый критерий/команда.
- Store и IPC предшествуют UI; approvals+log предшествуют реальным write/shell; metrics
  предшествуют stress; runner предшествует LLM; coordinator предшествует phrases/clipboard.
- Неизвестные системные возможности имеют null/unknown и тест отказа; реальные macOS smoke
  отделены от mock tests. Ни отсутствие монитора, ни отсутствие Ollama не выданы за проверку.
- Архитектурные варианты не оставлены на усмотрение исполнителя: C1–C5 фиксируют решение.
  Пользовательские P1/P2/P3 вынесены в явные gates до соответствующих задач, а не скрыты.
- Не создано ни одного файла приложения и не установлено зависимостей. После git commit
  повторно проверить документы, их количество, дословность AGENTS и чистоту дерева.
