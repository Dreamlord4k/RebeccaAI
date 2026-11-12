# D1 manual check — Reminder + Task

Use this after closing every running RebeccAI copy. The reminder script refuses
to start a second app copy and uses a disposable store.

## Reminder

```sh
sh scripts/d1-manual-bubble.sh
```

Expected:

1. About 12 seconds after launch the mascot shows «Проверить облачко D1».
2. В облачке **нет кнопок**; через 8–10 секунд оно исчезает.
3. Клик по облачку открывает чат.
4. После исчезновения в ближайших напоминаниях его нет; повторного облачка
   после restart нет.
5. «Отложить» можно только командой в чате; срок при этом не меняется.

## Task card

In the same disposable chat:

1. «Добавь задачу на сегодня: проверить чекбоксы».
2. «Покажи задачи» — должен появиться task card с номером и настоящим
   чекбоксом.
3. Поставить и снять галочку; текст задачи и daily-заметка не должны
   перезаписываться целиком.
4. «Перенеси задачу 1 на завтра» — сегодня задача должна остаться с пометкой
   «перенесено», завтра появиться unchecked-копия (в Obsidian-режиме); в
   локальном режиме задача просто переезжает.
5. Вечерняя проверка (23:00, настраивается) должна открыть task card; если
   приложение было закрыто — combined-review при следующем запуске.

Do not use the user's real `reminders.json`, `tasks.json` or Obsidian vault for
this check. The script isolates only the reminder store; for task-card checks use
a temporary `REBECCAI_GALLERY_DIR` and, if Obsidian is configured, a temporary
vault.
