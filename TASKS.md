# Последовательные задачи RebeccAI — Swift

Активный порядок после решения пользователя от 2026-10-29. Исходные задачи
Electron сохранены в [архиве](docs/archive/TASKS-electron.md) и Git. Чекбокс
ставится только после проверки; затем запись в docs/validation.md и отдельный
conventional commit. Делать по одной задаче в порядке ниже. Перед новым этапом
короткий план до 10 строк и «ок» пользователя; текущий переход и этап 1 уже
одобрены фразой «тестим и переходим». Если после двух попыток задача сломана,
откатить только свои незакоммиченные изменения задачи и спросить пользователя.

## S0 — смена стека

- [x] **S0.01 — AppKit spike.** Файлы: spikes/swift-mascot/*.
  Действие: отдельный прозрачный NSPanel, drag/click и пропуск кликов без
  зависимостей. Проверка: сборка Swift и ручные три сценария после Finder.
- [x] **S0.02 — Swift-план.** Файлы: PLAN.md, TASKS.md, DECISIONS.md, README.md.
  Действие: заменить активные контракты Electron на Swift, сохранить требования
  AGENTS и решение P1/P2/P3, указать сборку и поэтапную миграцию.
  Проверка: все функции v1 и границы безопасности есть в плане; старые
  документы доступны в архиве; команды и статусы не противоречат друг другу.

## S1 — нативный каркас

- [x] **S1.01 — SwiftPM и два окна.** Файлы: Package.swift, Sources/RebeccAI/App,
  Sources/RebeccAI/Windows, Sources/RebeccAI/Views, Sources/RebeccAICore,
  scripts/build-app.sh, scripts/run-app.sh, Info.plist.
  Действие: SwiftUI центр в NSWindow, AppKit маскот в NSPanel, статус-меню;
  close центра скрывает его, «Открыть центр» и «Выход» действуют.
  Проверка: SwiftPM build и scripts/check.sh, локальная .app запускается с двумя окнами;
  закрытие центра сохраняет маскота; меню открывает центр и завершает процесс.
- [x] **S1.02 — Клик, drag и click-through.** Файлы: Windows/Mascot*,
  Views/Mascot*, tests/RebeccAICoreChecks/*.
  Действие: перенести проверенный AppKit hit-test и порог 6 pt в одно окно;
  пустота отдаёт клики приложению под ней. Без постоянного опроса курсора.
  Проверка: Finder под пустотой получает клик; голова принимает клик и drag;
  первый drag после Finder плавен; выход курсора и возврат сохраняют доступность.
- [x] **S1.03 — Позиция и дисплеи.** Файлы: Windows/Position*, Settings/WindowState*,
  tests/RebeccAICoreChecks/*.
  Действие: атомарное сохранение x/y/displayId, восстановление и clamp целого
  окна в workArea, сброс из трея, реакция на смену дисплеев.
  Проверка: unit отрицательных координат/исчезновения экрана/Retina; drag,
  перезапуск и «Вернуть маскота». Физический второй монитор — NOT TESTED,
  если его нет.
- [x] **S1.04 — Spaces, focus и лёгкая инерция.** Файлы: Windows/Mascot*,
  Windows/Control*, tests/RebeccAICoreChecks/*.
  Действие: обычные Spaces, default не поверх fullscreen, no focus steal;
  мягкая инерция после release до 180 мс/30 pt, остановка у края и при Reduce
  Motion. Клик не запускает инерцию.
  Проверка: ручные Mission Control/fullscreen/Finder, серия быстрых drag,
  клик, край экрана, повторный запуск; инерция не скрывает задержку старта.
- [x] **S1.05 — Приёмка каркаса.** Файлы: README.md, docs/validation.md.
  Действие: точные команды сборки/запуска, ограничения неподписанной .app,
  итог этапа. Проверка: чистая сборка и тесты, два окна, tray, click/drag/
  click-through/restore, отсутствие внешних запросов; указать NOT TESTED.
  После отчёта остановиться до «ок» этапа 2.

## S2 — меню и настройки

- [x] **S2.01 — Схема настроек.** Settings/Schema.swift, tests/RebeccAICoreChecks/*:
  поля и defaults из PLAN, строгие границы и версия; тест valid/invalid.
- [x] **S2.02 — Store и миграции.** Settings/Store.swift, tests/RebeccAICoreChecks/*:
  атомарная очередь записи, corrupt backup, future version read-only;
  тест быстрых save, ошибка записи, перезапуск.
- [x] **S2.03 — UI центра.** Views/Settings*:
  русские формы и явные Save/Cancel, ошибки возле полей; ручная проверка
  всех настроек и сохранения после перезапуска.
- [x] **S2.04 — Компактное меню маскота.** Views/MascotMenu*,
  Windows/MenuLayout*: панель до 360×480 pt, поле ввода и место для tools;
  тест геометрии у краёв, Esc и сохранения позиции персонажа.
- [x] **S2.05 — Применение оконных настроек.** Windows/*:
  showOverFullscreen, тихий старт, изменение без перезапуска;
  ручная проверка Spaces/fullscreen и отсутствия кражи фокуса.

## S3 — tools, подтверждения и журнал

- [x] **S3.01 — Tool protocol и генератор реестра.** Tools/Contract.swift,
  ToolRegistryGenerator/*: одна папка → registry/LLM schema/UI;
  fixture-folder обнаруживается после сборки без правок другого исходника.
- [x] **S3.02 — Риски и runner.** Tools/Runner.swift, tests/RebeccAICoreChecks/*:
  read сразу, write/shell через одноразовое разрешение, отмена/timeout/queue;
  тест запрета handler до approval и смены аргументов.
- [x] **S3.03 — Подтверждение и журнал UI.** Views/Approval*, Logging/*:
  понятный preview, Allow/Cancel, bounded local logs;
  тест cancel/ошибки журнала и ручная проверка окна.
- [x] **S3.04 — Метрики и процессы.** System/*, Tools/system_stats,
  Tools/top_processes: CPU/RAM/disk/battery, sort/limit; тест парсеров и
  состояния unavailable, виджет только по клику.
- [x] **S3.05 — Поиск файлов.** Tools/find_files, Adapters/Spotlight*:
  literal mdfind, limit, кириллица и пробелы; тест пустых/недоступных результатов.
- [ ] **S3.06 — Открыть файл и Finder.** Tools/open_file,
  Tools/reveal_in_finder: realpath и повторная проверка цели; тест preview,
  conflict и отмены без открытия.
- [ ] **S3.07 — Приложения и URL.** Tools/open_app, Tools/open_url,
  Tools/youtube_search: валидация bundleId/http(s), подтверждение; тест
  опасных URL и точного сформированного адреса.
- [ ] **S3.08 — Obsidian.** Tools/obsidian_open:
  vault path/name из настроек, realpath containment, encoded URL;
  тест обхода через .. и symlink, пустого vault.
- [ ] **S3.09 — Запись txt.** Tools/write_txt, Adapters/Files*:
  разрешение, размер, overwrite fingerprint и atomic rename; тест
  symlink/special file/conflict и сохранения байтов.
- [ ] **S3.10 — Произвольный shell.** Tools/run_shell:
  до P2 задача остановлена. После решения — explanation, preview,
  spawn с лимитами/timeout/cancel; тест отсутствия запуска до approval.
- [ ] **S3.11 — Read-only allowlist.** System/ShellPolicy.swift:
  до P1 обход отключён; после решения строгая grammar и тесты
  shell-metacharacters без исполнения shell.
- [ ] **S3.12 — Приёмка tools.** docs/validation.md:
  все 11 tools через UI/runner, логи, отказ разрешения и ошибки;
  внешние действия проверять только на заранее согласованных целях.

## S4 — персонаж и стресс

- [ ] **S4.01 — Схема паков.** Character/*, characters/<id>:
  manifest/palette/phrases, выбор без имени персонажа в коде; тест
  другого fixture-пака и повреждённых данных.
- [ ] **S4.02 — Спрайты и fallback.** Views/Mascot*:
  шесть поз, alpha hit-test PNG и нейтральный силуэт; тест пропусков,
  прозрачности и отсутствия приватных PNG в Git.
- [ ] **S4.03 — Голограмма и живость.** Views/*:
  палитра из пака, scanlines/glitch, Reduce Motion и бюджет анимации;
  ручная проверка 0/4 и quiet без навязчивости.
- [ ] **S4.04 — Индикатор нагрузки.** System/Stress*:
  CPU/memory/swap/thermal, smoothing/hysteresis, 0–4 без Ollama;
  тест скачков и unavailable. Температура °C ждёт P3.
- [ ] **S4.05 — Приёмка персонажа.** Проверить два пака, шесть поз,
  fallback, нагрузку и отсутствие внешних артов/запросов.

## S5 — локальная модель

- [ ] **S5.01 — Ollama client.** LLM/Client.swift:
  только localhost, qwen3:8b, think:false, keep_alive, cancel;
  тест mock HTTP и отказ внешнему host.
- [ ] **S5.02 — История и промпт.** LLM/History.swift, LLM/Prompts.swift:
  bounded context, русский стиль и полезность; тест ограничения.
- [ ] **S5.03 — Tool calling.** LLM/ToolLoop.swift:
  схема из registry, тот же runner, bounded turns/cancel;
  тест read/write/invalid tool и отказа approval.
- [ ] **S5.04 — Чат UI.** Views/Chat*:
  ввод, статус модели, ошибки и остановка; ручной сценарий без Ollama.
- [ ] **S5.05 — Выгрузка модели.** LLM/Coordinator.swift:
  keep_alive idle, явная unload и отсутствие фонового запуска;
  тест таймера и отмены.
- [ ] **S5.06 — Приёмка Ollama.** С согласованной локальной установкой:
  живой qwen3:8b, tool read и write-confirmation; если модели нет —
  честный NOT TESTED и понятная инструкция.

## S6 — поведение и энергия

- [ ] **S6.01 — Активное приложение.** System/Activity*:
  NSWorkspace bundleId, без текста чужих окон; тест quiet list.
- [ ] **S6.02 — Fullscreen и разрешения.** Adapters/Accessibility*:
  AX только по инициативе пользователя; unknown → conservative quiet;
  ручная проверка grant/deny.
- [ ] **S6.03 — Политика тихого режима.** System/BehaviorPolicy.swift:
  browsers/video/games/fullscreen, ручные действия доступны; тест правил.
- [ ] **S6.04 — Реплики.** Character/Phrases*:
  шаблоны, эмоции и опциональная генерация только при уже загруженной LLM;
  тест русского ответа и запрета инициативы в quiet.
- [ ] **S6.05 — Экономия батареи.** System/Energy*:
  сниженные частоты, suspend/resume без пачек событий; тест scheduler.
- [ ] **S6.06 — Приёмка поведения.** Ручные браузер/fullscreen/battery
  и Reduce Motion; указать недоступные сценарии и разрешения.

## S7 — буфер обмена

- [ ] **S7.01 — Горячая клавиша.** App/Hotkeys*:
  регистрация/конфликт и явная активация; тест настройки.
- [ ] **S7.02 — Однократное чтение.** Adapters/Clipboard*:
  только по hotkey, короткий in-memory snapshot, без фонового polling;
  тест отсутствия чтения до события.
- [ ] **S7.03 — Три действия.** LLM/Clipboard* и Views/*:
  перевести на русский, сократить, объяснить через Ollama;
  копирование только отдельной кнопкой, тест cancel/таймаута.
- [ ] **S7.04 — Приёмка v1.** Полная локальная сборка, чек требований
  AGENTS.md, журнал проверок и рисков; распространение/подпись вне v1.
