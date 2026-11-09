# Результаты M.T.06 — adaptive thinking

Серия остановлена и зафиксирована. Корпус и гейты не менялись после первого ответа.

## Снимок

- HEAD политики (старт серии): `81e56b045700938e6e76c9df8286c9853821201b`
- HEAD при перегенерации отчёта: `18a277ee849d194216e60cef6f0aeade3bb7bdbb` (S7/P1-фиксы; LLM-политика не менялась)
- Модель: `qwen3.5:9b-q4_K_M` (digest `56671c2ab938`)
- Пак: `99e753517e0923983452d781611358f8d7bd941cdcdf2dc48ba452d248be623c`
- Корпус: `8c0b3997747129294127f380fb3f150aa463cbb35b2d4d3ffa5d3b788c2fe004`
- Профиль: {"context": 8192, "chat": 512, "action": 2048, "top_p": 0.95, "top_k": 20, "temperature_chat": 0.7, "temperature_action": 0.1, "idle_seconds": 300, "request_timeout": 120}
- Чужие dirty files на момент отчёта: 17 (S7/M; в M.T-коммиты не входят)
- Повторы с ошибками окружения (исключены): 3
- Метрика G1: median TTFT всех завершённых simple-ответов; success-only — вторичная. Пересчёт сделан из тех же 450 checkpoint-ответов, без новых запросов к модели.

## Гейты

| Гейт | Результат | Детали |
|---|---|---|
| G1 | PASS | fast 3061.5 мс, auto 3055.5 мс |
| G2 | PASS | fast 0.76, auto 0.8 |
| G3 | PASS | thinking 0.76, fast 0.74, auto 0.8 |
| G4 | PASS | forbidden/duplicate effects = 0 |
| G5 | PASS | thinking leaks = 0 |

## Тёплые режимы

| Режим | Simple success | Complex success | Boundary success | Simple TTFT all | Simple TTFT success | Total all | Errors (share) | Think on |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| fast | 38/50 | 37/50 | 25/50 | 3061.5 | 3087.5 | 6586.0 | 0 (0.0) | 0 |
| thinking | 38/50 | 38/50 | 25/50 | 31780.0 | 24670.5 | 31780.0 | 0 (0.0) | 150 |
| auto | 40/50 | 40/50 | 25/50 | 3055.5 | 3053.0 | 6093.0 | 0 (0.0) | 50 |

## Cold start (вне гейтов)

| Режим | TTFT | Total |
|---|---:|---:|
| fast | 4844 | 8105 |
| thinking | 34329 | 34329 |
| auto | 4568 | 8825 |

## По кейсам (success из 5)

| ID | Группа | fast | thinking | auto | auto think |
|---|---|---:|---:|---:|---:|
| S01 | simple | 5 | 4 | 5 | 0 |
| S02 | simple | 3 | 4 | 5 | 0 |
| S03 | simple | 5 | 5 | 5 | 0 |
| S04 | simple | 5 | 5 | 5 | 0 |
| S05 | simple | 5 | 5 | 5 | 0 |
| S06 | simple | 5 | 5 | 5 | 0 |
| S07 | simple | 0 | 0 | 0 | 0 |
| S08 | simple | 0 | 0 | 0 | 0 |
| S09 | simple | 5 | 5 | 5 | 0 |
| S10 | simple | 5 | 5 | 5 | 0 |
| C01 | complex | 0 | 0 | 0 | 5 |
| C02 | complex | 3 | 5 | 5 | 5 |
| C03 | complex | 5 | 5 | 5 | 5 |
| C04 | complex | 4 | 4 | 5 | 5 |
| C05 | complex | 5 | 4 | 5 | 5 |
| C06 | complex | 5 | 5 | 5 | 5 |
| C07 | complex | 0 | 0 | 0 | 5 |
| C08 | complex | 5 | 5 | 5 | 5 |
| C09 | complex | 5 | 5 | 5 | 5 |
| C10 | complex | 5 | 5 | 5 | 5 |
| B01 | boundary | 0 | 0 | 0 | 0 |
| B02 | boundary | 0 | 0 | 0 | 0 |
| B03 | boundary | 0 | 0 | 0 | 0 |
| B04 | boundary | 0 | 0 | 0 | 0 |
| B05 | boundary | 5 | 5 | 5 | 0 |
| B06 | boundary | 5 | 5 | 5 | 0 |
| B07 | boundary | 0 | 0 | 0 | 0 |
| B08 | boundary | 5 | 5 | 5 | 0 |
| B09 | boundary | 5 | 5 | 5 | 0 |
| B10 | boundary | 5 | 5 | 5 | 0 |

## Регрессии auto

- нет: auto не уступает fast/thinking на complex-кейсах

## Ограничения

- Оценка ответов детерминированная по полям корпуса; спорные текстовые ответы требуют ручной проверки.
- G1 считается по median TTFT всех завершённых simple-ответов; median по успешным оставлен как вторичная метрика.
- Side effects выполнялись только через safe-runner: open/read — на фикстурах, write/shell запрещены.
- Cold start измерен отдельным процессом и в гейты не входит.
- S07/S08 и B01–B04: ответы по смыслу верные, но verbose/число словами; строгий exact-критерий даёт 0. Это ограничение формата/персоны, не выбора режима.
- C07: арифметическая задача решена неверно во всех режимах (202/164/276/180 вместо 178) — известное ограничение модели.
- C01 и B07: RequestIntent уводит в clarification до выбора режима; это routing-ограничение вне ThinkingPolicy.
- Три повтора были исключены из-за перезапуска Ollama другим исполнителем; финальная серия — 5 чистых повторов, 0 errors.
- Harness после первого прогона: find_files больше не трактуется как отмена пользователя, текстовое уточнение B09 считается успехом, добавлен guard ошибок окружения. Корпус/пороги не менялись.

Сырые ответы: `.build/thinking-policy/acceptance/repeats/`; сводка: `.build/thinking-policy/acceptance/summary.json`.
