# D1 manual bubble check

Use this after closing every running RebeccAI copy. The script refuses to start
a second copy and uses a disposable reminder store.

```sh
sh scripts/d1-manual-bubble.sh
```

Expected:

1. About 12 seconds after launch, the mascot shows a reminder bubble
   «Проверить облачко D1» with «Готово», «Отложить», «В чат», «Свернуть».
2. «Свернуть» hides the bubble but leaves the compact bell badge; clicking the
   badge reopens the reminder.
3. Closing the bubble or the badge does **not** mark the task completed.
4. «Готово» completes the task; the bubble disappears and the center's
   «Напоминания» section shows it in «Архив».
5. «Отложить» moves only the notification by 10 minutes; the deadline in the
   archive/list is unchanged.
6. Turn on quiet mode: idle phrases are suppressed, but this explicitly
   requested reminder still appears.
7. With Ollama stopped, steps 1–5 still work; D1 does not require the model at
   delivery time.

Do not use the user's real `reminders.json` for this check. The script's
`REBECCAI_GALLERY_DIR` isolates the app-owned store.
