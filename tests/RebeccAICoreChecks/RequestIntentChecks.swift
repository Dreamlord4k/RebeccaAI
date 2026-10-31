import RebeccAICore

func requestIntentChecks() -> [(String, Bool)] {
    [
        ("intent routes direct action", RequestIntent.classify("Открой Telegram") == .action),
        ("intent routes question about film", RequestIntent.classify("Как открыть фильм в Telegram?") == .question),
        ("intent routes ordinary conversation", RequestIntent.classify("Мне понравился фильм про приложения") == .conversation),
        ("intent asks about embedded action", RequestIntent.classify("Думаю, открыть Telegram") == .unclear),
        ("explicit intent wins", RequestIntent.classify("Открой Telegram", selection: .conversation) == .conversation),
    ]
}
