# RebeccAI

Локальный ИИ-помощник для macOS Apple Silicon: отдельный маскот, центр
управления, расширяемые функции и Ollama на этом же компьютере.

Проект переходит с Electron на Swift/AppKit + SwiftUI. Проверенный нативный
[прототип маскота](spikes/swift-mascot/MascotSpike.swift) плавно перетаскивается
после перехода из Finder, различает клик и drag в одной области и пропускает
клики через пустую часть окна. Полная Swift-версия ещё строится по TASKS.md.
Предыдущий Electron-каркас доступен в истории Git и docs/archive/.

Для повторения проверки прототипа на Mac:

```sh
sh spikes/swift-mascot/build.sh
spikes/swift-mascot/.build/MascotSpike.app/Contents/MacOS/MascotSpike
```

Остановить прототип: Ctrl+C в том же терминале. Сборка использует установленный
Swift Command Line Tools и создаёт неподписанную .app только внутри проекта.
Ollama для каркаса не требуется. Приватные арты персонажа в Git не входят.

- [Активный план](PLAN.md)
- [Задачи и критерии](TASKS.md)
- [Решения и открытые вопросы](DECISIONS.md)
- [Результаты проверок](docs/validation.md)
- [Исходная спецификация](AGENTS.md)
