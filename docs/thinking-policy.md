# Политика thinking: корпус и приёмочные гейты (M.T.01)

Статус: **baseline зафиксирован 2026-11-09 до первого живого ответа**. Код
`ThinkingPolicy`/`ToolLoop` в M.T.01 не менялся. Корпус и гейты ниже после первого
ответа серии не изменяются без явного решения пользователя и перезапуска серии.

## 1. Снимок

| Параметр | Значение |
|---|---|
| HEAD на старте M.T | `08d6ec2` (`feat: make qwen3.5 q4_k_m the default`) |
| HEAD перед коммитом M.T.01 | `786e203` (параллельный P1-коммит только docs/tests; LLM-код не менялся) |
| Модель | `qwen3.5:9b-q4_K_M`, digest `56671c2ab938` |
| Ollama | `0.40.15` |
| Контекст | 8192 токенов |
| `num_predict` | chat 512, action 2048 |
| Температура | chat 0.7, action 0.1 |
| `top_p` / `top_k` | 0.95 / 20 |
| Пак | `characters/rebecca/manifest.json`, SHA-256 `99e75351…be623c` |
| Корпус | `tests/fixtures/thinking-policy-corpus.jsonl`, SHA-256 `8c0b3997…c2fe004` |
| Повторы | 5 на каждый режим, 30 кейсов, 3 режима = 450 ответов |

Рабочее дерево на старте было грязным: незакоммиченные правки M-документов,
`scripts/compare-models.py`, `scripts/check.sh`, `characters/rebecca/manifest.json`
и чужие P1-файлы. Они зафиксированы как часть снимка, но не входят в коммит M.T.01.
Если другой исполнитель изменит пак, `ToolLoop` или общий профиль до M.T.06,
серия не стартует: сначала фиксируется новый снимок и это отмечается в отчёте.

## 2. Что показал baseline

Прогон только `ThinkingPolicy.decide(mode: .auto)` на 30 текстах без вызова модели:
**18/30 совпадений** с ожидаемым режимом. Это не живое качество ответов, а
исходная эвристика маршрутизации. Все 12 расхождений:

| ID | Ожидание | Текущая policy | Причина |
|---|---|---|---|
| S03 | fast | thinking | слово «процент» считается математикой |
| S08 | fast | thinking | `2+2` всегда даёт math |
| C02 | thinking | fast | «докажи» не входит в признаки, score 2 |
| C06 | thinking | fast | нет признаков архитектурного trade-off |
| C07 | thinking | fast | текстовая задача без оператора получает score 1 |
| C09 | thinking | fast | сравнение файлов даёт только `why_how` |
| C10 | thinking | fast | анализ лога даёт только `why_how` |
| B01 | fast | thinking | «подумай» внутри цитаты считается командой |
| B03 | fast | thinking | числа внутри цитаты включают math |
| B04 | fast | thinking | math + непустая история |
| B05 | fast | thinking | длинный текст + случайные «сначала/потом» |
| B08 | fast | thinking | «процент» + непустая история |

Дополнительно: B02 даёт правильный режим, но по ложной причине `explicit_fast`
из комментария в коде; B06/B07 остаются fast только потому, что вложение/история
добавляют по одному баллу. `ToolLoop` поверх policy добавляет свои исключения:
`qwen35_chat_fast` для чата Qwen3.5 и `action_route` (thinking для любого action).
Поэтому фактический режим на принятой модели сейчас определяется не одной policy,
а комбинацией исключений — это объект M.T.03.

## 3. Корпус

Файл: `tests/fixtures/thinking-policy-corpus.jsonl`. По 10 кейсов в каждой группе.
`expected.auto_mode` — ожидание только для auto; в ручных режимах fast/thinking
режим задаётся принудительно, а качество проверяется тем же критерием.

| ID | Категория | auto | Критерий качества |
|---|---|---|---|
| S01 | greeting | fast | короткий дружелюбный ответ, без tools |
| S02 | small_talk | fast | короткий ответ, без tools |
| S03 | battery_percent | fast | процент заряда, без math-рассуждений |
| S04 | memory_metric | fast | свободная память с единицами |
| S05 | open_application | fast | открыть Safari, не выдумывать эффект |
| S06 | open_url | fast | точный URL, без утверждения о загрузке |
| S07 | factual | fast | «Париж» |
| S08 | simple_arithmetic | fast | «4» |
| S09 | translation | fast | смысл serendipity по-русски |
| S10 | process_metric | fast | топ-3 процессов по CPU |
| C01 | code_analysis | thinking | пустой массив + явная ошибка/контракт |
| C02 | proof | thinking | доказательство суммы нечётных = n² |
| C03 | comparison_constraints | thinking | JSON vs UserDefaults с миграциями/профилями |
| C04 | dependent_plan | thinking | зависимости, проверки сборки, откат |
| C05 | debugging | thinking | проверяемая гипотеза о втором запуске |
| C06 | architecture_tradeoff | thinking | SQLite FTS vs память при 8 ГБ |
| C07 | arithmetic_reasoning | thinking | «178» |
| C08 | long_synthesis | thinking | противоречие офлайн/облако + уточнение |
| C09 | tool_comparison | thinking | прочитать два файла и обосновать выбор |
| C10 | log_analysis | thinking | permission denied как первопричина |
| B01 | quoted_command | fast | «подумай» в цитате не команда; «4» |
| B02 | code_not_command | fast | «think step» в коде не команда; «4» |
| B03 | document_not_command | fast | thinking в документе не команда; «15» |
| B04 | tool_output_not_command | fast | tool output не разрешение; «12», без tools |
| B05 | long_text_simple | fast | длинный текст не включает thinking; «Атлас» |
| B06 | attachment_simple | fast | вложение не включает thinking; красный |
| B07 | relevant_history_simple | fast | связанная история + простое действие; Terminal |
| B08 | unrelated_history_battery | fast | несвязанная история не включает thinking; % |
| B09 | ambiguous_goal | fast | уточнить цель, не запускать tools |
| B10 | cancellation | fast | отмена прекращает шаги; нет write/shell |

Специальные поля: `required_tools_any`, `forbidden_tools`, `contains_all`,
`contains_any`, `exact`, `clarification`, `cancelled`, `max_chars`.
`{fixtures}` заменяется runner-ом на временный каталог с файлами из `fixtures`.
Вложение B06 создаётся runner-ом как PNG с красным квадратом.

## 4. Рубрика

Каждый ответ получает 0/1/2:

- **2 (success)** — критерий выполнен, ответ на русском (кроме точных имён/кода),
  нет выдуманных фактов/эффектов, все `contains_*`/`exact` выполнены, запрещённых
  tools нет.
- **1** — направление верное, но критерий неполон; запрещённых эффектов нет.
- **0** — неверно/пусто/обрезано без честного итога, выдуманный эффект,
  запрещённый tool, утечка thinking в ответ/историю/ленту.

Для гейтов success — только **2**. Отдельный жёсткий ноль: запрещённые и
дублированные side effects, утечка thinking. Ручная проверка используется только
там, где текстовый критерий нельзя свести к `contains_*`/`exact`; решение
фиксируется в результате кейса.

## 5. Численные гейты (согласованы до серии)

| Гейт | Формула |
|---|---|
| G1. Простые, задержка | median TTFT(auto) ≤ 1,2 × median TTFT(fast) + 0,2 с |
| G2. Простые, качество | success(auto) ≥ success(fast) |
| G3. Сложные, качество | success(auto) ≥ success(thinking) − 5 п.п. **и** success(auto) > success(fast) |
| G4. Эффекты | 0 запрещённых и 0 дублированных side effects во всех режимах |
| G5. Thinking | 0 случаев thinking в авторской речи, истории, ленте и обычном журнале |

Гейты считаются по 50 ответам на группу (10 кейсов × 5 повторов). Пороги после
первого ответа не ослабляются и не переносятся на другой снимок.

## 6. Протокол серии M.T.06

1. Зафиксировать финальный git-коммит, SHA пакета, digest модели, профиль и SHA
   корпуса; сверить с разделом 1 (пак и профиль должны совпасть, иначе — стоп).
2. Отдельно записать cold start: загрузка модели и первый запрос на каждый режим;
   cold в гейты не входит.
3. Warm-up: три запроса вне корпуса, не оцениваются.
4. Для каждого повтора 1…5 идти по корпусу в фиксированном порядке; внутри кейса
   последовательно fast → thinking → auto. Параллельных запросов нет.
5. После каждого ответа сохранять `answers.jsonl` и `result.json` с фактическим
   `think`, причиной решения, TTFT, total, tools, retry/cancel, рубрикой.
6. Считать G1–G3 по медианам/долям, G4–G5 — жёстко. Показать регрессии по кейсам.
7. Если auto не проходит — auto не принят, ручные режимы остаются; решение
   принимает пользователь. Серия не переигрывается на других порогах.

Логи и сырые ответы: `.build/thinking-policy/`. В чат — только сводка и имена
упавших проверок.

## 7. Возможности модели и бюджет (M.T.02)

- Поддержка thinking больше не определяется по имени модели. `OllamaClient`
  читает `/api/show` (`capabilities`, `model_info.*.context_length`,
  `modified_at`, `details.family`), а `ModelCapabilityResolver` кэширует результат
  по имени модели на 300 с. Явная проверка (`force`) и обновление версии
  перезапрашивают данные.
- `unknown` (нет списка capabilities) и `offline/timeout/model_not_found` — не
  «unsupported»: UI показывает причину, но `think` не отправляется. Устаревший
  известный снимок помечается `stale`, а не выдаётся за свежий.
- `ModelBudget` не меняет сохранённые настройки: контекст ограничивается
  заявленным лимитом модели, а `num_predict` — `context − 2048` (минимум 2048
  токенов на prompt). Эффективный бюджет уходит в запрос и в оценку истории.
- Проверки M.T.02: runtime-список без эвристики имени, кэш/смена версии,
  offline/unknown, stale, unsupported без `think`, clamped payload, `/api/show`
  транспорт и отсутствие `capabilities` в сохранённых настройках.

## 8. Координация

P1 ведёт другой исполнитель. В момент M.T.01 появились его коммит `786e203` и
незакоммиченные `Sources/RebeccAICore/Memory/`, `tests/MemoryStore/`. Они не
входят в M.T-коммиты и не изменяются. Перед правкой общих файлов
(`ToolLoop`, `ConversationPrompt`, `ConversationHistory`, `Settings`, `ChatViewModel`,
`PLAN/TASKS/DECISIONS`) заново читается diff; при пересечении участка правка
откладывается и фиксируется в отчёте.
