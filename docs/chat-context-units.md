# C1 — контекст action-ходов и единицы

Дата: 2026-11-09. Модели: `qwen3.5:9b-q4_K_M`, `gemma4:e4b`. Профиль: context
8192, chat 512, top_p 0.95, top_k 20/64, chat `think:false`.

## Что проверяли

Сценарий:

1. Action-ход получает от `system_stats` число `1646182400` байт и отвечает
   «Свободно 1646182400 байт.».
2. Следующий запрос: «переведи в гигабайты».
3. В фактическом chat-prompt должны быть вопрос action-хода, финальный ответ с
   числом, но не должно быть `tool`-сообщений, `toolCalls`, аргументов и
   технического вывода.

## Фактический prompt

Обе модели получили одинаковую структуру:

```
system: <chat rules>
user: Сколько сейчас свободно оперативной памяти?
assistant: Свободно 1646182400 байт.
user: переведи в гигабайты
```

Проверено: `prompt_has_number=true`, `prompt_has_tool=false`,
`prompt_has_tool_calls=false`. Полные prompt/ответы:
`.build/chat-context-units/qwen2.json`, `.build/chat-context-units/gemma.json`.

## Живые ответы

| Модель | Конвертация | Перевод текста | Время |
|---|---|---|---|
| Qwen3.5 Q4_K_M | «1646182400 байт — это ровно 1.53 ГБ» | serendipity → «серендипность», объяснение корректное | 6,3 с / 5,4 с |
| Gemma 4 E4B | «Это 1.5 ГБ.» | serendipity → «удачная/счастливая случайность», корректно | 7,3 с / 3,5 с |

Оба ответа используют двоичное деление (1024³): 1,53 GiB; в десятичной
конвенции было бы 1,65 GB. Модели не перепутали конвертацию с переводом текста.

## Вывод

- Реестр единиц, `UnitConversion` и отдельный tool в C1 **не нужны**: после
  C1.01 обе модели справляются сами, включая различение «перевести число в ГБ»
  и «перевести слово».
- C1.01 в итоге сохраняет в chat-контексте **user-запрос + финальный
  assistant-ответ** action-хода. Вариант «только assistant» Qwen3.5 отвергал:
  «в переписке не было числа», поэтому user-запрос нужен для grounding.
- Ограничение: конвертация остаётся арифметикой модели; округление и выбор
  1024³ vs 1000³ не фиксируются кодом. При ошибке в будущем нужен общий
  калькулятор/конвертер отдельным решением, а не хардкод единиц здесь.
- S7-перевод выделения использует отдельный `SelectionTranslation` и не затронут;
  его проверки входят в полный `check.sh`.

## Воспроизведение

```sh
xcrun swiftc -parse-as-library -I .build/swiftpm/out/Products/Debug \
  tests/AgentEvaluation/ChatContextUnitsProbe.swift \
  .build/swiftpm/out/Products/Debug/RebeccAICore.o \
  -o .build/chat-context-units/chat-context-units-probe
.build/chat-context-units/chat-context-units-probe "$PWD" qwen3.5:9b-q4_K_M .build/chat-context-units/qwen.json
.build/chat-context-units/chat-context-units-probe "$PWD" gemma4:e4b .build/chat-context-units/gemma.json
```
