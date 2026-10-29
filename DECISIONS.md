# Решения RebeccAI — Swift/macOS

Дата: 2026-10-29, Asia/Yekaterinburg. Прямые указания пользователя и AGENTS.md
имеют приоритет; исходное требование Electron заменено его явным решением
«тестим и переходим». Старые решения и проверки Electron — в
[архиве](docs/archive/DECISIONS-electron.md) и Git.

| ID | Решение и причина |
| --- | --- |
| S01 | Swift 6.4 + AppKit для маскота/окон/системы, SwiftUI для центра и форм. Только macOS Apple Silicon; пользователь выбрал нативный стек после проверки прототипа. |
| S02 | S0.01: первый drag после Finder, клик «Меню» в той же области и click-through пустоты вручную подтвердил пользователь. Прототип собран имеющимся CLT без пакетов. |
| S03 | Центр и маскот — два постоянных окна одного процесса. Закрытие центра скрывает его; статус-меню открывает/завершает. Постоянное третье окно не нужно. |
| S04 | Порог drag 6 pt. AppKit обрабатывает mouseDown/Dragged/Up и двигает NSWindow без JS/IPC. После проверки базы допустима инерция до 180 мс/30 pt; Reduce Motion её отключает. |
| S05 | Геометрический hit-test до PNG; позже alpha по спрайту. Пустоты пропускают клик, возврат курсора восстанавливает интерактивность. Меню — компактная панель до 360×480 pt. |
| S06 | SwiftPM с Core library и исполняемым набором проверок; build script собирает локальную неподписанную .app. На имеющихся CLT отсутствуют XCTest и TestingMacros, поэтому S1.01 использует свой проверочный executable без установки Xcode. |
| S07 | Реестр tools будет генерироваться при сборке из одной папки на tool. Нужен build-time generator, поскольку обычный Swift не обнаруживает новые типы как Vite glob. Изменение существующих системных портов — отдельная задача. |
| S08 | ToolRunner один для UI/текста/LLM. Read немедленно; write/shell только после одноразового preview/approval. Исключение allowlist выключено до P1. |
| S09 | URLSession собственного кода обращается только к локальной Ollama. open_url передаёт подтверждённый адрес внешнему браузеру. Произвольный shell заблокирован до P2. |
| S10 | Настройки, позиция и журнал локальны, versioned и atomic. Перенос старой Electron-позиции — отдельная проверка в S1.03; никакие пользовательские данные не удаляются при смене кода. |
| S11 | Пак персонажа содержит только JSON/локальные изображения; код не ветвится по имени персонажа. До приватных артов рисуется собственный нейтральный силуэт. |
| S12 | В v1 локальная неподписанная .app, без DMG, notarization, автообновления, облака, голоса и vision. |
| S13 | Значение температуры в °C неизвестно до P3; thermal state — отдельный сигнал. Давление памяти обозначается оценкой. |
| S14 | NSWorkspace даёт активный bundleId; AXFullScreen — best-effort только с разрешением пользователя. Отказ даёт unknown/conservative quiet, не аварийное завершение. |
| S15 | Скан и постоянный опрос clipboard запрещены: чтение только по горячей клавише, копирование результата отдельно. |
| S16 | Позиция Swift хранится в Application Support/RebeccAI/Native/window-state.json атомарно; отдельная папка исключает коллизию с Electron-файлом на case-insensitive APFS. Старые координаты читаются при отсутствии нативного файла и переводятся из top-left в bottom-left. |

## Открытые решения

- **P1 — shell allowlist.** AGENTS.md говорит «shell ВСЕГДА подтверждать», но
  затем допускает read-only исключение при настройке. Пока исключение выключено.
  Перед S3.11 нужно согласовать точную трактовку.
- **P2 — внешняя сеть и run_shell.** Код приложения не обращается к внешней сети,
  но явно разрешённая shell-команда или внешний браузер могут это сделать.
  Перед S3.10 нужно согласовать границу; до этого произвольный shell не выполнять.
- **P3 — температура.** Публичного стабильного источника градусов °C в исходной
  спецификации нет. До решения показывать unknown и использовать thermal state.

Остальные ограничения исходного AGENTS.md сохраняются: инструменты работают в
правах пользователя, macOS TCC ограничивает чтение файлов, артефакты персонажа
приватны, ложное обнаружение любой игры/видео не обещается. Подтверждение
действия не является sandbox для произвольной shell-команды.

## Проверенное окружение

- macOS 27.0.1, Apple Silicon; Node/npm есть, Ollama не обнаружена при проверке
  этапа 0. Это не означает, что Ollama нельзя установить позднее.
- `xcrun swiftc --version`: Apple Swift 6.4, CLT SDK macOS 27.0.
- `sh spikes/swift-mascot/build.sh`: PASS после направления module cache в
  `spikes/swift-mascot/.build/`; неподписанная .app запускается.
- Ручная проверка S0.01: PASS по трём сценариям, см. docs/validation.md.
- S1.01: SwiftPM Core checks, release .app, два окна и действия меню-бара
  проверены. Второй монитор, полноэкранные приложения и инерция ещё НЕ проверены.

## Источники API

- [AppKit event handling](https://developer.apple.com/documentation/appkit/event-handling)
- [NSWindow ignoresMouseEvents](https://developer.apple.com/documentation/appkit/nswindow/ignoresmouseevents)
- [NSViewRepresentable](https://developer.apple.com/documentation/swiftui/nsviewrepresentable)
- [SwiftPM build tool plugin](https://docs.swift.org/latest/documentation/packagemanagerdocs/writingbuildtoolplugin/)
- [URLSession](https://developer.apple.com/documentation/foundation/urlsession)
