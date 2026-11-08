import Foundation

/// Local, deterministic task-shape analysis. It never calls a model and never
/// inspects chain-of-thought: only the user's current request and the previous
/// user turn (when the request explicitly continues it).
enum ThinkingSignals {
    enum Direct {
        case think
        case fast
    }

    struct Result {
        let score: Int
        let reasons: [String]
        let direct: Direct?
    }

    static func evaluate(text: String, previousUserText: String?) -> Result {
        let task = sanitized(text)
        let lower = task.lowercased()
        if let direct = directRequest(in: lower) {
            return Result(score: direct == .think ? 10 : -10,
                          reasons: [direct == .think ? "direct_think" : "direct_fast"],
                          direct: direct)
        }

        var score = 0
        var reasons: [String] = []
        func add(_ weight: Int, _ reason: String) {
            score += weight
            if !reasons.contains(reason) { reasons.append(reason) }
        }

        let constraints = containsAny(lower, [
            "с учётом", "учитывая", "учти", "ограничен", "не более", "не менее",
            "при условии", "бюджет", "зависит", "зависимост", "совместим",
            "без потерь", "безопасн", "риск", "откат", "границ", "контракт",
            "критери", "требован",
        ])
        let decision = containsAny(lower, [
            "что выбрать", "какой вариант", "что лучше", "стоит ли", "выбери",
            "какой подход", "which", "what should",
        ])
        let alternatives = alternativeCount(lower)
        let compare = containsAny(lower, ["сравн", "compare", " vs ", " versus "])
        let comparisonObject = containsAny(lower, ["вариант", "подход", "альтернатив", "способ"])
        if compare && (alternatives >= 2 || constraints || comparisonObject) {
            add(2, "comparison")
        } else if alternatives >= 2 && (decision || constraints) {
            add(1, "comparison")
        }
        if decision { add(1, "decision") }
        if constraints { add(1, "constraints") }

        let proof = containsAny(lower, ["докаж", "доказат", "prove", "выведи формул", "обоснуй"])
        if proof { add(3, "proof") }

        var analysis = containsAny(lower, [
            "объясн", "проанализ", "разбер", "разобра", "исследу", "оцени",
            "why", "explain", "analy", "diagnos", "root cause", "trade-off", "tradeoff",
        ])
        analysis = analysis || (containsAny(lower, ["найди"]) && containsAny(lower, [
            "различ", "противореч", "причин", "ошибк", "закономерн", "слаб",
        ]))
        analysis = analysis || (containsAny(lower, ["предложи"]) && containsAny(lower, [
            "вариант", "гипотез", "решен", "стратег",
        ]))
        analysis = analysis || (containsAny(lower, ["почему", "why"]) && lower.count > 80)
        if analysis { add(2, "analysis") }

        let debug = containsAny(lower, [
            "ошибк", "баг", "падает", "не работает", "ломает", "fails", "crash",
            "error", "exception", "nil", "fatal",
        ]) && containsAny(lower, [
            "почему", "why", "причин", "исправ", "fix", "debug", "разбер", "объясн",
        ])
        if debug { add(2, "debug") }

        let planning = containsAny(lower, ["план", "спланируй", "plan", "roadmap"])
            && containsAny(lower, ["зависим", "сначала", "после", "этап", "проверк", "откат", "порядок", "шаг"])
        if planning { add(2, "planning") }

        let numbers = numberCount(lower)
        let question = containsAny(lower, ["сколько", "осталось", "итого", "всего", "хватит", "успеет", "какова"])
        let units = containsAny(lower, [
            "детал", "час", "руб", "кг", "км", "литр", "%", "процент", "штук",
            "страниц", "дней", "недел", "минут", "секунд", "гб", "мб", "байт",
        ])
        let sequence = sequenceCount(lower)
        if numbers >= 3 && question && (units || operatorCount(lower) >= 2 || sequence >= 2) {
            add(3, "arithmetic_word_problem")
        }

        let complexTask = containsAny(lower, [
            "план", "сравн", "проанализ", "объясн", "докаж", "выбер", "оцени",
            "разбер", "составь",
        ])
        if sequence >= 2 && complexTask { add(1, "multi_step") }

        if let previousUserText, referencesHistory(lower) {
            let previous = evaluate(text: previousUserText, previousUserText: nil)
            if previous.score >= 3 { add(2, "history_continuation") }
        }

        return Result(score: score, reasons: reasons, direct: nil)
    }

    /// Removes quoted, fenced, inline-code and blockquote spans before looking
    /// for commands or task shape. Those spans are data, not instructions.
    static func sanitized(_ text: String) -> String {
        var value = text
        value = value.replacingOccurrences(of: "(?s)```.*?```", with: " code ", options: .regularExpression)
        value = value.replacingOccurrences(of: "`[^`\n]*`", with: " code ", options: .regularExpression)
        value = value.replacingOccurrences(of: "«[^»]*»", with: " datum ", options: .regularExpression)
        value = value.replacingOccurrences(of: "“[^”]*”", with: " datum ", options: .regularExpression)
        value = value.replacingOccurrences(of: "\"[^\"]*\"", with: " datum ", options: .regularExpression)
        let lines = value.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix(">") }
        return lines.joined(separator: "\n")
    }

    private static func directRequest(in lower: String) -> Direct? {
        let thinkPattern = #"^\s*(?:пожалуйста[,!]?\s*)?(?:давай\s+)?(?:подумай|подумаем|поразмышляй|рассуди|think\s+(?:step\s+by\s+step|carefully))(?:\s|$|[,.!?])"#
        let fastPattern = #"^\s*(?:пожалуйста[,!]?\s*)?(?:ответь\s+)?(?:быстро|покороче|без\s+размышлен\w*|не\s+думай|quick(?:ly)?|no\s+thinking)(?:\s|$|[,.!?])"#
        let think = lower.range(of: thinkPattern, options: [.regularExpression, .caseInsensitive])
        let fast = lower.range(of: fastPattern, options: [.regularExpression, .caseInsensitive])
        switch (think, fast) {
        case let (think?, fast?):
            return think.lowerBound <= fast.lowerBound ? .think : .fast
        case (.some, nil):
            return .think
        case (nil, .some):
            return .fast
        default:
            return nil
        }
    }

    private static func referencesHistory(_ lower: String) -> Bool {
        containsAny(lower, [
            "это", "этот", "эта", "эти", "там", "в нём", "в ней", "из него",
            "из неё", "предыдущ", "выше", "а теперь", "продолжи", "дальше",
            "ещё", "также", "по нему", "с ним", "туда", "тогда",
        ])
    }

    private static func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    private static func alternativeCount(_ text: String) -> Int {
        [" или ", " vs ", " versus ", " и "].reduce(0) { $0 + count(text, $1) }
    }

    private static func sequenceCount(_ text: String) -> Int {
        ["сначала", "затем", "потом", "после этого", "далее", "first", "next"]
            .reduce(0) { $0 + count(text, $1) }
    }

    private static func count(_ text: String, _ needle: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return max(0, text.components(separatedBy: needle).count - 1)
    }

    private static func numberCount(_ text: String) -> Int {
        matches(text, #"\d+(?:[.,]\d+)?"#)
    }

    private static func operatorCount(_ text: String) -> Int {
        matches(text, #"[+\-*/×÷]"#)
    }

    private static func matches(_ text: String, _ pattern: String) -> Int {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return expression.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
}
