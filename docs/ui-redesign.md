# U10 — Редизайн интерфейса и design handoff

Status: native v8 accepted by user on 2026-12-07; legacy rendering retired; full check/release/ship passed (`48de618`).
Date: 2026-11-21, updated 2026-12-06.

Уточнение при нативной приёмке 2026-12-06: нижняя строка имени модели и
«ЛОКАЛЬНО» удалена по просьбе пользователя. Chat остаётся 420×720, thread —
580, composer — 88; footer отсутствует. Исходные PNG сохраняют историю handoff,
эта поправка в tokens v8 имеет приоритет над их нижней строкой.

## Источники

- `~/.pencil/documents/90ac054b-ff42-49c9-8876-a4c23d99163a/untitled.pen`
  — визуальный источник: 30 верхнеуровневых фреймов, component sheet, redlines,
  microcopy и detail-спеки.
- `design/tokens/rebeccai.tokens.json` v8 — единственный источник значений для кода.
- `design/exports/` — reference PNG для визуальной сверки, не production-ассеты.
- `design/tokens/` — согласованные tokens и точная спецификация четырёх состояний знака.
- `design/README.md` — mapping frame → SwiftUI view → state.

Правило: если код расходится с `rebeccai.tokens.json`, прав файл токенов.
`.pen` в Git не кладём: он encrypted и большой. В Git — токены, экспорты и README.
Пять старых справочных листов помечены `ARCHIVE V4` и не являются спецификацией
реализации. Mapping и границы их применения — `design/README.md`;
`design/frames.json` содержит размеры, тип ссылки и хеши всех 60 PNG.

## Границы

U10 меняет только UI-слой. Core, tool contracts, authorization, Runner, память,
напоминания, голосовой capture и модель не переписываются.

Не входит в U10:

- новые позы и спрайты персонажа; используются текущие 6 поз;
- новые tools, новые эффекты, новая модель или облако;
- WebView/HTML-порт дизайна вместо нативного SwiftUI;
- светлая тема, App Store-подпись, notarization;
- изменение поведения чата, approvals или voice draft.

Спрайты пака теперь отслеживаются Git по решению S209 (2026-12-06), но U10
их не расширяет.

## Окна

| Окно | Размер | Строки |
|---|---|---|
| chat | 420×720 | header 52, thread 580, composer 88; без foot |
| expanded | 960×720 | titleBar 34, columns 686 (sidebar 268 / main 692), main thread 600, main composer 86; без statusStrip и foot |
| menu | 320×420 | titleBar 32, statusStrip 24, body 364 |
| telemetry | 320×320 | titleBar 34, body 238, foot 48; без statusStrip |
| modal | 360×auto | bar 28, body auto |
| control center | 860×620 | titleBar 34, nav 236×312, body fill, foot 54 |
| control center / Модель | 860×860 | та же сетка, body выше |
| thought bubble | 232×auto | отдельное облачко |

Уточнение пользователя 2026-12-07: в телеметрии остаются только CPU, RAM, GPU и диск всего Mac. Строки ресурсов Ollama, теплового состояния, сервиса/модели и весь раздел диагностики удалены; исходные reference PNG остаются историческими.

На экранах меньше целевого размера окно клампится по `visibleFrame`; контент
не должен обрезаться. Для 420×720 нужен compact-фолбэк, если высота экрана
не позволяет окно целиком.

## Типографика

- Сообщения: Golos Text 15 / 1.45, weight 600.
- Meta: Golos Text 10; 8 pt допустим только для изображения знака.
- Заголовки menu/telemetry: JetBrains Mono 10.5 / 500 / tracking 2.6,
  без курсива; в чатах имени нет.
- Техническое: JetBrains Mono 10–12, минимум 10.
- Ниже 10 pt текста нет; 8 pt — только mark.

Golos Text и JetBrains Mono с OFL добавлены в `resources/fonts`; источник,
закреплённая версия и SHA-256 — `design/fonts.json`. Это ресурсы приложения,
не системная установка. Подключение к рендереру и обновление постоянного
FontCoverage — U10.02/U10.07. Fallback SF Pro Text / SF Mono использует те же
размеры контейнеров; переносы строк нужно проверять отдельно. Курсив заголовкам
не требуется.

## Handoff

`U10.01` считается готовым, когда:

- `design/tokens/rebeccai.tokens.json` добавлен в репозиторий;
- все 30 фреймов пере-экспортированы в `design/exports/{1x,2x}`; старые 4 внешних
  PNG не используются и не переносятся (пользовательские исходники не удаляются);
- `design/README.md` содержит mapping frame → view → state;
- Golos Text и JetBrains Mono + OFL лежат в `resources/fonts`, либо fallback
  явно зафиксирован в README;
- `mark` имеет 4 состояния или точную пиксельную спецификацию;
- исправлены два контентных расхождения:
  - `IAjsf` не повторяет «РЕБЕККА /» в meta сообщения;
  - menu/expanded не показывают `gemma4:e4b`, если выбран Qwen3.5.

## Mapping

Таблица ниже задаёт целевые имена представлений, а не утверждает их наличие в
коде. Полный mapping на текущие entry points и обязательные состояния без
отдельного макета — `design/README.md`. У пяти архивных листов из таблицы
(`JGs6k`, `Q2cxL`, `Rr8ra`, `uW6Dc`, `nrbWV`) геометрия и тексты не переносятся:
их заменяют tokens v8 и контракт состояний handoff.

| Frame | View | State |
|---|---|---|
| `A6IvRb` | `ChatPanelView` / `ChatTranscriptView` | stream |
| `y7nhE7` | `ChatEmptyState` | empty |
| `X9MVQ` | `MicPermissionState` | permission |
| `mI97e` | `OfflineState` | offline |
| `ZgcHW` | `ChatTranscriptView` | long text |
| `MENVz` | `LoadingState` | loading |
| `C2tsi2` | `MotionPolicy` | reduce motion |
| `SO8kw` | `ModePopover` | mode |
| `djlGn` | `VoiceOverlay` | recording |
| `yvWeZ` | `VoiceOverlay` | transcribing |
| `U4LRBZ` | `MenuPanelView` | menu |
| `FZLBG` | `TelemetryWindowView` | normal |
| `McfsB` | `TelemetryWindowView` | high load |
| `IAjsf` | `ExpandedChatView` | history + chat |
| `wRmfz` | `ControlCenterView` | Персонаж |
| `fHwWA` | `ControlCenterView` | Чаты |
| `QMUOl` | `ControlCenterView` | Память |
| `gH6sl` | `ControlCenterView` | Модель |
| `YDJyS` | `ControlCenterView` | Сайты |
| `Rzhq6` | `ControlCenterView` | Тихий режим |
| `A7FdIp` | `ControlCenterView` | Obsidian |
| `y2mIPn` | `ControlCenterView` | Система |
| `NbYvy` | `ControlCenterView` | Журнал |
| `JGs6k` | `DesignPrimitives` | component sheet |
| `Q2cxL` | `docs/ui-redesign.md` | redlines |
| `Rr8ra` | `ChatCopy` | microcopy |
| `uW6Dc` | `DesignPrimitives` | detail @2x |
| `nrbWV` | `DesignTokens` | style system |
| `fhtDW` | `ThoughtBubbleView` | thought |
| `iaOkk` | `ChatMessageView` | text formats |

## Задачи

- `U10.01` — design freeze и handoff.
- `U10.02` — `DesignTokens`, `InterfaceTheme`/`InterfaceTypography`, примитивы.
- `U10.03` — чат 420: header, thread, composer и состояния; без foot.
- `U10.04` — menu 320, telemetry 320×320, expanded 960.
- `U10.05` — control center 860, 9 страниц, формы и footer.
- `U10.06` — modal/approval, task/reminder, toasts, empty/error.
- `U10.07` — шрифты, mark-состояния, VoiceOver, Reduce Motion/Transparency.
- `U10.08` — визуальная сверка, приёмка, удаление старых путей.

## Приёмка

- Все окна совпадают по строкам и размерам из таблицы; на маленьком экране
  нет обрезанного контента.
- Все состояния чата, menu, telemetry, expanded и control center доступны
  в `--ui-gallery`.
- Визуальная сверка с `design/exports` на 1x/2x; нет обрезанных текстов,
  «плывущих» заголовков и неверных отступов.
- Контраст текста ≥ 4.5:1; технический кегль ≥ 10 pt; семантические подписи
  состояния реализованы. Ручной VoiceOver отложен за пределы этой приёмки.
- Reduce Motion отключает blink/глитч; Reduce Transparency не ломает поверхности.
- После явной приёмки 2026-12-07 старый UI удалён; v8 используется по умолчанию.
- Core/tool tests не регрессируют; в конце — полный `check.sh` и release `.app`.

## Риски

- macOS ARM64 runner/шрифты и реальные window sizes могут отличаться от Pen.
- Четыре состояния `mark` заданы точными операциями над исходным изображением
  (`design/tokens/mark-states.json`), реализация подключена; ручная доступность отмечена в acceptance record.
- 420×720 больше текущих 340×480; на маленьких экранах нужен compact-режим.
- PNG включают тень/выход обводки: размер растра не равен размеру окна.
  Логические размеры и фактические PNG-размеры разделены в `design/frames.json`.
- Для загрузки нет источника байтового прогресса: основной макет показывает
  честное ожидание без процентов/байтов. Статические числа в остальных макетах
  — только fixtures, не значения для production.
