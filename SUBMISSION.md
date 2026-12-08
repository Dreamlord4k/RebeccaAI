# Сдача RebeccAI

## Репозиторий и новая работа

- [Исходный код](https://github.com/Dreamlord4k/RebeccaAI) — локальный ИИ-помощник для macOS Apple Silicon с маскотом, чатом, инструментами, телеметрией и центром управления.
- В рамках задания принят и включён по умолчанию [редизайн U10](docs/u10-acceptance.md): новые нативные поверхности чата, HUD и центра управления по [токенам v8](design/tokens/rebeccai.tokens.json); старый UI удалён. Дополнительно созданы два независимых CI workflow.
- До задания существовали Core, инструменты, локальная Ollama, голосовой adapter и предыдущий UI. Их готовность не выдаётся за новую работу U10.

## Quality CI

- [Workflow 01 — Quality CI](.github/workflows/01-quality.yml): автоматически на push в `main` и pull request, также вручную.
- [Успешный запуск на `831ba9a`](https://github.com/Dreamlord4k/RebeccaAI/actions/runs/47937836287) и [артефакт `quality-log`](https://github.com/Dreamlord4k/RebeccaAI/actions/runs/47937836287/artifacts/16181271495). Проверены 767 Core checks, 37/37 агентных сценариев, Whisper adapter, release `.app` и 80 нативных снимков U10; обязательный `SKIP` считается ошибкой.
- Журнал показывает шаги подготовки arm64, корпус из 20 голосовых фикстур и итоги проверок. Ранние красные запуски выявили скрываемый Core exit, нехватку корпуса и таймаут старта Whisper; исправления: [Core gate](https://github.com/Dreamlord4k/RebeccaAI/commit/87bf305), [корпус](https://github.com/Dreamlord4k/RebeccaAI/commit/f816edd), [прогрев и диагностика](https://github.com/Dreamlord4k/RebeccaAI/commit/bcddf42). [Подробности](docs/validation.md).

## Project CI

- [Workflow 02 — Project CI](.github/workflows/02-project.yml) запускается вручную через **Actions → 02 - Project CI → Run workflow**; вход — исходники текущего коммита, без пользовательских файлов и Ollama.
- [Успешный запуск на `831ba9a`](https://github.com/Dreamlord4k/RebeccaAI/actions/runs/47937881611) создал заметку через production `ToolRunner.write_text` в отдельном временном vault и 80 нативных PNG U10.
- [Артефакт заметки и audit](https://github.com/Dreamlord4k/RebeccaAI/actions/runs/47937881611/artifacts/16181006926): `vault/CI-Note.md`, `tool-log.json`, `result.json`. [Артефакт галереи](https://github.com/Dreamlord4k/RebeccaAI/actions/runs/47937881611/artifacts/16180816239): 80 PNG и `manifest.json`. Они создаются в job из текущих исходников; скачанные копии проверены по содержимому.

## Модели и ограничения

- [Декларация моделей](AI_MODELS.md). Оба CI workflow не вызывают LLM; приложение для чата требует локальную Ollama, для диктовки — локальный whisper.cpp.
- Приложение неподписано и предназначено для Apple Silicon. V1.01 ещё открыт; CI не заменяет ручную проверку микрофона, VoiceOver и физических изменений мониторов.
- Репозиторий закрытый. Доступ преподавателю **пока не выдан**: нужен его GitHub username для приглашения. Без приглашения ссылки на runs и артефакты не откроются. Артефакты этих запусков сохраняются 90 дней, до 8 марта 2027 года.
