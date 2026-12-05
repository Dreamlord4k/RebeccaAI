# Design system — U7.2 typography

> Historical: this document describes the U7.2 typography decision. The current
> interface redesign is specified in [U10 — UI redesign](ui-redesign.md).

## Направление U8 (2026-11-08)

Пользователь выбрал вариант A («Рабочая станция») и попросил более стильный,
слегка минималистичный интерфейс. Gallery показывает сравнительные концепции;
они не являются работающими формами. Навигация отделена от содержимого,
акценты сдержанны, повторные заголовки и декоративные подписи убираются.

Cyberpunk RUS BY LYAJKA разрешён пользователем как кандидат для коротких
заголовков. Переданный архив проверен CoreText: кириллица, Ё/ё, латиница и
цифры присутствуют без fallback, но отсутствуют №, тире и многие знаки.
`COPYRIGHT.txt` содержит только copyright Bitstream и SIA Tilde; условия
встраивания и license URL отсутствуют также в метаданных шрифта. По явному
повторному указанию пользователя файл включён локально только для фиксированного
заголовка «Центр управления»; Rubik Mono One и Rubik остаются для прочего UI.
SHA-256 файла: `2723496e92fa6ece527d85b8ba0be77b3897cb5a8179b99befa63a7ceb080d4c`.
Источники: https://fonts-online.ru/fonts/cyberpunkrus-lyajka и
https://vseshrifty.ru/fonts/cyberpunkrus-lyajka.

Статус: выбран вариант **B — Rubik Mono One + Rubik 400** (2026-11-03).
Дата: 2026-11-03. Проверка файлов — CoreText, без системного fallback.

## Роли и размеры

| Роль | Размер | A | B |
|---|---|---|---|
| Заголовок раздела / чата | 18 pt | Russo One | Rubik Mono One |
| Подзаголовок, подтверждение | 16 pt | Russo One | Rubik Mono One |
| Метка раздела | 13 pt | Russo One | Rubik Mono One |
| Текст чата и ввода | 16 pt | Rubik 400 | Rubik 400 |
| Метка поля / служебная строка | 13–14 pt | Rubik 400/500 | Rubik 400/500 |

Декоративный заголовочный шрифт не используется для длинных ответов. Тело
остаётся пропорциональным Rubik 400; цифры телеметрии — Rubik с
`monospacedDigit()`. Rubik поставляется variable-файлом и инстанцируется на
весе 400 через CoreText, поэтому это именно Regular, а не Light.

## Варианты

- **A:** Russo One для заголовков + Rubik 400 для текста. Более узкие,
  «плакатные» заголовки; длинный русский текст читается как обычный UI.
- **B:** Rubik Mono One для заголовков + Rubik 400 для текста. Широкие
  моноширинные заголовки; заметно сильнее характер, но занимает больше места.
  **Выбран пользователем 2026-11-03** и применяется в U7.2.02.

Оба варианта показаны в `TypographyPreviewCard`: центр управления, длинный чат,
URL/кириллица/№/—/°, поле ввода с selection, approval. Галерея:
`Button("Сравнить типографику A/B")` в окне `--ui-gallery`.

## Файлы и лицензии

| Файл | Семейство | Лицензия | SHA-256 |
|---|---|---|---|
| `resources/fonts/RussoOne-Regular.ttf` | Russo One | OFL 1.1 | `bc0abcc660bd8b7ad3000ecb2898a27c58a29a50f7ec81652fa12e75148d09df` |
| `resources/fonts/Rubik[wght].ttf` | Rubik variable | OFL 1.1 | `1b3a7437ba2af80e465e773ed60c5036d1ba6ace492d89046dbcf18fb31e4e88` |
| `resources/fonts/RubikMonoOne-Regular.ttf` | Rubik Mono One | OFL 1.1 | `b22624b6a36e543e942106edfccd198c50b57b65b924bfe02a6f0a5699429e6b` |

Источники: `google/fonts` (OFL-каталоги `russoone`, `rubik`, `rubikmonoone`).
Лицензии лежат рядом с файлами. Шрифты не устанавливаются в систему и не
загружаются приложением из сети; `scripts/build-app.sh` копирует их в
`RebeccAI.app/Contents/Resources/fonts`, `InterfaceTypography` регистрирует их
через `CTFontManagerRegisterFontsForURL` в процессе приложения.

Glitch Goblin остаётся только визуальным ориентиром: автор не заявляет
русский язык, поэтому файл не включён и не подменяется системным шрифтом.

## Проверка

- `sh scripts/check-ui.sh` — PASS: `FontCoverage` проверил Russo One, Rubik и
  Rubik Mono One; все А–Я/а–я, Ё/ё, цифры, №, —, °, латиница и URL-пунктуация
  найдены без fallback.
- `TypographySnapshot` отрендерил оба варианта:
  `.build/u7.2/typography-a.png` (1680×986) и
  `.build/u7.2/typography-b.png` (1680×992). Это offscreen-рендер того же
  `TypographyPreviewCard`, а не системный screenshot.
- `sh scripts/build-app.sh` — PASS; в `.build/RebeccAI.app/Contents/Resources/fonts`
  находятся все три файла и три OFL-текста.
- Запуск `open -na .build/RebeccAI.app --args --ui-gallery` создал процесс
  галереи; захват экрана в этой сессии недоступен (`screencapture` не получил
  изображение дисплея). Визуальная проверка пользователем — через галерею или PNG.

## Решение

Пользователь выбрал **B**. U7.2.01 закрыта; `TASKS.md` и `docs/validation.md`
содержат запись о выборе. U7.2.02 применяет Rubik Mono One для заголовков и
Rubik 400 для текста во всём интерфейсе.
