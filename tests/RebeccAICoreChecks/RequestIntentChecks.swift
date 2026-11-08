import RebeccAICore

func requestIntentChecks() -> [(String, Bool)] {
    [
        ("intent routes direct action", RequestIntent.classify("Открой Telegram") == .action),
        ("intent routes question about film", RequestIntent.classify("Как открыть фильм в Telegram?") == .question),
        ("intent routes ordinary conversation", RequestIntent.classify("Мне понравился фильм про приложения") == .conversation),
        ("intent asks about embedded action", RequestIntent.classify("Думаю, открыть Telegram") == .unclear),
        ("explicit intent wins", RequestIntent.classify("Открой Telegram", selection: .conversation) == .conversation),
        ("opening verbs and polite prefix share one parser", ["Открой", "Открыть", "Запусти", "Запустить", "Можешь открыть", "Пожалуйста, открой"].allSatisfy { CommandVerb.openingSubject($0 + " Telegram") == "Telegram" }),
        ("infinitive opening enables application tools", ToolPlan.names(for: "можешь открыть приложение").contains("open_app_named")),
        ("explicit role exit routes the next command to action", RequestIntent.classify("Хватит игры, покажи топ процессов") == .action),
        ("new writing verbs route to action", ["Перепиши файл", "Замени слово", "Допиши в заметку", "Обнови текст", "Поправь файл", "Вставь строку"]
            .allSatisfy { RequestIntent.classify($0) == .action }),
        ("how-to questions do not execute", ["Покажи, как открыть файл", "Расскажи, как открыть файл", "Объясни, как создать заметку"]
            .allSatisfy { RequestIntent.classify($0) == .question }),
        ("negated action is not an action", RequestIntent.classify("Не создавай файл") == .conversation),
        ("discussion about a film is conversation", RequestIntent.classify("Дискуссия о кино") == .conversation),
        ("installed application question routes to question", RequestIntent.classify("Установлен ли «Телеграмм»? Я мог опечататься.") == .question),
    ]
}

func chatInputKeyPolicyChecks() -> [(String, Bool)] {
    [
        ("Enter and keypad Enter submit", ChatInputKeyPolicy.action(keyCode: 36, shift: false, command: false, option: false, control: false, hasMarkedText: false) == .submit &&
            ChatInputKeyPolicy.action(keyCode: 76, shift: false, command: false, option: false, control: false, hasMarkedText: false) == .submit),
        ("Shift+Enter inserts a newline in both Enter forms", ChatInputKeyPolicy.action(keyCode: 36, shift: true, command: false, option: false, control: false, hasMarkedText: false) == .newline &&
            ChatInputKeyPolicy.action(keyCode: 76, shift: true, command: false, option: false, control: false, hasMarkedText: false) == .newline),
        ("IME marked text is never submitted", ChatInputKeyPolicy.action(keyCode: 36, shift: false, command: false, option: false, control: false, hasMarkedText: true) == .passThrough),
        ("Escape closes without modifiers", ChatInputKeyPolicy.action(keyCode: 53, shift: false, command: false, option: false, control: false, hasMarkedText: false) == .escape),
        ("modified Enter passes through", ChatInputKeyPolicy.action(keyCode: 36, shift: false, command: true, option: false, control: false, hasMarkedText: false) == .passThrough),
    ]
}
