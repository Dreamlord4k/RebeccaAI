# A1 manual microphone checklist

Use the release app built by `scripts/build-app.sh`:

```sh
open /Users/syntax/Documents/ChatGPT/rebeccai/.build/RebeccAI.app
```

Quit any older RebeccAI copy first (menu bar icon → «Выход»). Use a test chat;
do not delete real conversations. The app bundles bond005 q8_0 and whisper-server
under `Contents/Resources/whisper`.

## Checks

- [ ] First mic press shows the macOS microphone permission prompt; allow it.
      Deny it once in System Settings and confirm the app reports “Нет доступа к
      микрофону”; re-enable and retry.
- [ ] Hold the mic, say «Проверка голосового ввода, один два три», release.
      Text appears in the draft. It is **not** sent automatically.
- [ ] Hold, drag up at least 40 pt until «Зафиксировано», release. Recording
      continues and the Stop button remains visible. Stop leaves the text.
- [ ] Start, press Esc. The original draft is restored; no voice text remains.
- [ ] Start with an existing draft. Type/edit manually while recording. The
      manual text is preserved; final text does not duplicate the partial.
- [ ] Start, open «Новый чат» during recording. A late final does not insert
      into the new chat; the old capture is cancelled or reports the change.
- [ ] Start, unplug/change the headset or input device. Capture stops with a
      visible reason; no hidden restart.
- [ ] VoiceOver: focus the mic button, use Space/Return to start/stop; labels
      «Начать/Остановить/Зафиксировать/Отменить диктовку» are present.
- [ ] Persistent indicator shows state and elapsed time while recording/locked.
- [ ] Repeat hold/release 10 times without restarting the app. At least 9/10
      starts must enter «Запись»; no stuck «Готовлю микрофон…» longer than ~3 s.
      A release during startup must not cancel silently: it starts, then finalizes.
- [x] Audio route: play music in the Bluetooth headphones, remember the normal
      output quality/rate. Start and stop a short dictation. Music must return to
      normal **without quitting RebeccAI**; no low-rate/HFP hiss or muffled sound.
      Check `system_profiler SPAudioDataType` before/after: output should stay
      high-quality (e.g. 44.1 kHz), and the input should not remain running.
      **PASS 2026-11-14 (user confirmation after engine-release fix).**
- [ ] Optional: speak a short Russian phrase with a number/date; verify the
      draft uses digits and remains editable.

Record PASS/FAIL for each row in `docs/a1-acceptance.md` section 6. A1.02–A1.05
remain unchecked until these pass.
