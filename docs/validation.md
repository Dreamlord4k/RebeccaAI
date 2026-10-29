# Проверки реализации

Записи добавляются после фактической проверки каждой задачи. PASS означает наблюдаемый
результат; NOT TESTED сопровождается причиной. До T1.02 приложение запускать нечего.

## T1.01 — Подготовка установки

- Дата: 2026-10-29 (Asia/Yekaterinburg).
- Команды: `node --version`, `npm --version`, `uname -m` и `npm view` для всех 12 пакетов
  из DECISIONS.md с полями version/engines/peerDependencies/peerDependenciesMeta.
- Факт: Node `v24.20.0`, npm `11.19.0`, arm64; версии и обязательные peer диапазоны
  согласованы на уровне опубликованных метаданных npm. Первое `npm view` в ограниченной
  среде вернуло ENOTFOUND; повтор только для чтения с разрешённым доступом к registry прошёл.
- PASS: точные версии и команды установки записаны в DECISIONS.md.
- NOT TESTED: установка, `npm ls`, сборка и запуск Electron; это задачи T1.02–T1.03.
- Подтверждение: пользователь ответил «Да, устанавливай» на отдельный запрос об установке
  перечисленных 12 npm-пакетов локально в проект. Установка относится к T1.02.

## T1.02 — Пакеты и конфигурация

- Дата: 2026-10-29 (Asia/Yekaterinburg).
- Действие: две согласованные команды `npm install --save-exact` и
  `npm install -D --save-exact` с версиями из DECISIONS.md; `--no-audit --no-fund`
  убрали необязательные сетевые проверки/сообщения.
- PASS: `npm ls --depth=0` завершился с кодом 0, перечислил все 12 пакетов без invalid/missing.
- PASS: `node -p 'process.arch'` → `arm64`; корневая запись package-lock.json содержит точные
  версии без caret/tilde. `git diff --check` не нашёл ошибок пробелов.
- NOT TESTED: `npm run build` и запуск приложения — точек входа ещё нет, они создаются в T1.03.

## T1.03 — Два окна с минимальным React

- Дата: 2026-10-29 (Asia/Yekaterinburg).
- PASS: `npm run typecheck` и `npm run build`, включая отдельные main/preload bundles и два
  `out/renderer/{control,mascot}/index.html`.
- PASS: `npm run dev` запускает локальный Vite на `127.0.0.1:5173` и Electron; macOS Window
  menu перечисляет оба окна. Через UI проверены текст и оформление control, силуэт mascot.
- PASS: после остановки Vite `npm run start` загружает оба окна через `file://`; через UI
  проверены видимый силуэт и читаемый control. Screenshot mascot показывает только форму без
  непрозрачной заливки фона. `impeccable detect --json` для двух renderer-папок → `[]`.
- Сбой и исправление: бинарный файл Electron не скачался стандартным Node-загрузчиком; архив
  официального релиза скачан напрямую, SHA-256 совпал с checksums.json установленного пакета.
  Первый production mascot не был виден при `ready-to-show`; показ перенесён на
  `did-finish-load`, повторный production screenshot успешен.
- NOT TESTED: точный click-through на пустотах, drag, Spaces и второй монитор — задачи
  T1.06–T1.09. Нативный vibrancy оценён по внешнему виду, системный режим Reduce Transparency
  отдельно не проверялся.

## T1.04 — Узкий IPC и защита renderer

- Дата: 2026-10-29 (Asia/Yekaterinburg).
- PASS: `npm run typecheck`, `npm test -- tests/ipc.test.ts` (4 теста) и `npm run build`.
  Тесты проверяют точный URL, зарегистрированный webContents, main frame, и отклонение
  лишних/слишком больших аргументов; production CSP содержит `connect-src 'none'`.
- PASS: `npm run dev` и `npm run start` открыли control; текст `v0.1.0` получен через IPC.
  В DevTools команда `typeof require` дала `undefined`. Собранный preload экспортирует
  только getVersion и openControl, без общего send/invoke.
- PASS по исходному коду: popup и последующие navigation отклоняются, запросы permission
  отклоняются. Открытие внешнего адреса намеренно появится только в tool с подтверждением.
- NOT TESTED: фактическая попытка внешнего popup/iframe и ручной вызов openControl из mascot;
  нет соответствующих кнопок до T2.06. Это не основание утверждать защиту от всех видов
  вредоносного контента.

## T1.05 — Жизненный цикл и трей

- Дата: 2026-10-29 (Asia/Yekaterinburg).
- PASS: `npm run typecheck`, `npm run build`, `npm run dev`; app создал значок в строке меню.
- PASS: после `⌘W` AX macOS показывал окно «RebeccAI — маскот», а control был скрыт.
  Пользователь вручную подтвердил, что пункты «Открыть центр» и «Выход» сработали; после
  «Выход» dev-процесс завершился с кодом 0.
- PASS: второй запуск `node_modules/electron/dist/Electron.app/Contents/MacOS/Electron .`
  при работающем первом завершился с кодом 0 за 0.15 с, первый dev-процесс остался
  активным. Single-instance lock не оставил второго процесса.
- PASS: собственные 16×16 и 32×32 PNG-template созданы из SVG-геометрии; `sips` подтвердил
  размеры. SVG напрямую `sips` не декодировал, поэтому PNG включены как runtime-ресурсы.
- NOT TESTED: визуальный подсчёт окон после второго запуска — macOS оказалась заблокирована.
  Краткоживущий второй процесс и активный первый подтверждают отсутствие второго
  постоянного экземпляра; аппаратный сценарий можно повторить после разблокировки.

## T1.06 — Позиция и мониторы

- Дата: 2026-10-29 (Asia/Yekaterinburg).
- PASS: `npm run typecheck`, `npm test -- tests/position.test.ts tests/window-state.test.ts`
  (7 тестов), `npm run build`. Покрыты отрицательные координаты, малая workArea,
  повреждённый JSON, исчезнувший дисплей и DIP при scaleFactor 2.
- PASS: через системное меню macOS окно перемещено в центр; `window-state.json`
  сохранил `{displayId:2,x:1200,y:635}`. После остановки и повторного `npm run dev`
  пользователь увидел маскота в центре. Через трей «Вернуть маскота» вернул отдельное
  окно в правый нижний угол; файл стал `{displayId:2,x:2384,y:1224}`.
- Ранее принятая за второй маскот картинка находилась внутри окна ChatGPT с выводом
  диагностического снимка; повторная проверка учитывала только отдельное окно приложения.
- NOT TESTED: физическое отключение монитора; доступен один дисплей. Его сценарий
  проверен через модель геометрии в тестах.
