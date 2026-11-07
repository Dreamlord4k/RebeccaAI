# M.03 — Gemma 4 E4B и реальный Ollama runtime

Дата: 2026-11-08. Модель установлена по разрешению пользователя:
`ollama pull gemma4:e4b` (9,5 ГБ). Сырые результаты:
`.build/model-comparison/gemma-capabilities/results.json`.

## Runtime и модель

- Ollama 0.40.14; модель `gemma4:e4b`, digest `eb2177adf764…`.
- Квантование `nvfp4`, 9 461 576 343 байт; `requires 0.31.0` — установленная
  версия совместима.
- Контекст модели 131072; профиль приложения 8192.
- `ollama show` заявляет completion, vision, audio, tools, thinking (default true).
- Аудио и изображения передаются через native `/api/chat` в поле `images`;
  отдельный `input_audio` OpenAI-compatible endpoint не понадобился.

## Матрица возможностей (реальные запросы)

| Возможность | Результат | Доказательство |
|---|---|---|
| Text | PASS | «Да, я готова.»; usage fields присутствуют |
| Tools | PASS | `get_weather` с `{"city":"Париж"}`; usage fields |
| Streaming | PASS | 105 чанков; TTFT 173 мс после загрузки; 33,5 ток/с |
| Cancellation | PASS (client abort) | закрытие после первого чанка; следующий запрос 192 мс |
| Thinking | PASS | thinking trace 950 символов; при 1024 токенах финальный ответ «391» |
| Usage | PASS | `prompt_eval_count`, `eval_count`, `eval_duration` во всех запросах |
| Image / OCR | PASS | изображение «РЕБЕККА-742» → «РЕБЕККА-742», 3,07 с |
| Audio native | PASS | WAV «Проверка связи. Код 742» → «742.», 1,51 с |
| Audio OpenAI fallback | FAIL (optional) | `/v1/chat/completions` + `input_audio` не сработал; native путь достаточен |

## Важные детали

- Первый текстовый запрос после загрузки: TTFT 8,06 с, 3,9 ток/с; это загрузка
  модели, а не прогретая скорость. M.04 измеряет cold start отдельно.
- При `think: true` и `num_predict: 256` модель израсходовала лимит на reasoning
  и не выдала финальный текст. С `num_predict: 1024` финальный ответ получен;
  приложение использует `think: false`.
- Отмена проверена закрытием HTTP-соединения и успешным следующим запросом;
  глубокая проверка остановки серверной генерации не выполнялась.
- Аудио через `images` — особенность Ollama, а не стандартный MIME-контракт;
  M.06 фиксирует это в матрице вложений.

## Вывод

Обязательные для M модальности доступны на существующей Ollama: текст, tools,
streaming, thinking, usage, изображения и аудио. Блокера и необходимости менять
движок нет. `M.03` можно закрывать; сравнение M.04 запускается на том же
runtime.
