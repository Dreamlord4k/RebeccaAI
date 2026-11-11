# M.04e — Qwen3.5-9B smoke (Q4_K_M / Q6_K)

Дата: 2026-11-08. Сырые результаты:
`.build/model-comparison/qwen35-smoke/results.json`.
Модели: `qwen3.5:9b-q4_K_M` (6,6 ГБ) и `qwen35-q6` (Q6_K из HF,
`.build/model-comparison/qwen35-q6/Qwen_Qwen3.5-9B-Q6_K.gguf`, 8,0 ГБ в Ollama).
MLX не использовался.

## Модели

- Q4_K_M: architecture qwen35, 9.0B, Q4_K_M, 262144 context, vision + tools + thinking.
- Q6_K: architecture qwen35, 9.2B, Q6_K, 262144 context, tools + thinking, без vision
  в текущем `ollama create` (mmproj не добавлялся; для M.04f нужен текст).
- Оба шаблона — qwen3.5/gguf_chat_template; tool calls структурированные.

## Режимы

- **A** — action: `think:true`, `num_predict 2048`;
- **B** — fast chat: `think:false`, `num_predict 512`;
- **C** — default: поле `think` не передано, `num_predict 2048`.

## Результаты

| Проверка | Q4_K_M | Q6_K | Вывод |
|---|---:|---:|---|
| N02/N03/N23 × 10, режим A | 30/30 tool calls | 30/30 tool calls | PASS |
| Структурированные tool calls (не XML) | 30/30 | 30/30 | PASS |
| Thinking присутствует в A | 30/30 | 30/30 | PASS |
| N03/N23 × 10, режим B | — | 20/20 tool calls | PASS |
| N02 × 10, режим B | — | 0/10 tool calls | FAIL как action; B годится только для чата |
| N02/N03/N23 × 5, режим C | — | 15/15 tool calls, thinking present | PASS |
| Recommended sampling × 5, режим A | — | 15/15 tool calls | PASS |
| Простой чат B | — | TTFT 201 мс, total 2,36 с, thinking отсутствует | PASS (<3 с) |
| Простой чат A/C | — | TTFT 34,7 / 56,9 с | медленно |
| Сложный чат A/C | — | пустой ответ: 2048 токенов ушло в thinking | FAIL/ограничение |
| Сложный чат B | — | 27,4 с, есть ответ | работает, но медленно |
| RAM (ollama ps) | 5,04 ГБ | 6,59 ГБ | PASS <12 ГБ |
| Один экземпляр | 1 | 1 | PASS |
| Русский | да | да, но emoji в простом чате | ограничение стиля |

Q6 в A: медианы N02 4,99 с, N03 9,55 с, N23 7,44 с. Q4: 4,57/8,11/5,97 с.
В B N02 выдаёт 13, 12, 5, 2, 3, 6, 8, 10, 0, 25 — это ложные ответы без чтения
файла; для action-маршрута B недопустим.

## Go/no-go

**GO для M.04f** по явным критериям: структурированные tool calls, ≥9/10 на
A, `think:false` отключает thinking, простой чат <3 с, RAM <12 ГБ, один
экземпляр, русский ответ есть.

**Уточнение:** GO относится к **action-маршруту**. Чат с thinking не проходит:
простой чат A/C TTFT 34,7/56,9 с, сложный A/C — пустой ответ при 2048 токенах.
Для M.04f чат Qwen3.5 должен идти с `think:false`, а не с общим `auto`.

**Ограничение:** thinking в чате при `num_predict 2048` может не оставить
финального ответа на сложном запросе; M.04f с chat auto/512 нужно оценивать
именно как ограничение профиля, а не как PASS. Q6 без vision — для M.04f
используется только текст.
