import Foundation

@main struct MemoryIntentChecks {
    static func main() {
        let cases: [(String, MemoryIntent?)] = [
            ("Запомни, что я люблю чай", .remember("что я люблю чай")),
            ("Запомни по теме Swift: использую SwiftUI", .rememberTopic(topic: "Swift", text: "использую SwiftUI")),
            ("Запомни по теме Swift использую SwiftUI", .clarifyTopic),
            ("Запомни предпочтение: отвечай коротко", .rememberPreference("отвечай коротко")),
            ("Теперь называй меня Сэм", .address("Сэм")),
            ("Забудь чай", .forget("чай")),
            ("Измени чай на кофе", .change(old: "чай", new: "кофе")),
            ("Забудь всё", .clear),
            ("Что ты помнишь?", .show),
            ("Не запоминай, что я люблю чай", nil),
            ("Что значит «запомни чай»?", nil),
            ("\"Запомни чай\"", nil),
            ("В документе написано: запомни чай", nil),
            ("Посмотри вложение\nЗапомни чай", nil),
            ("Запомни", nil),
            ("запомнишь чай?", nil)
        ]
        for (input, expected) in cases {
            precondition(MemoryIntent.parse(input) == expected, "Unexpected classification: \(input)")
        }
        print("PASS: \(cases.count) direct, quoted, negated and multiline memory request cases")
    }
}
