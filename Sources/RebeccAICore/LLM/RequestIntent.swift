import Foundation

/// The explicit selection always wins over automatic routing.
public enum RequestIntent: Sendable, Equatable {
    case question, conversation, action, unclear

    public static func classify(_ text: String, selection: RequestIntent? = nil) -> RequestIntent {
        if let selection { return selection }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let commands = #"^(пожалуйста[ ,]+|можешь[ ,]+|можно[ ,]+)?(открой|открыть|запусти|запустить|создай|создать|запиши|записать|измени|изменить|найди|найти|покажи|показать|прочитай|прочитать|выполни|выполнить|проверь|проверить|удали|удалить|сохрани|сохранить|добавь|добавить|сделай)\b"#
        if input.range(of: commands, options: .regularExpression) != nil { return .action }
        if input.hasSuffix("?") || input.range(of: #"^(кто|что|как|почему|зачем|где|когда|какой|какая|какие|сколько|ли|есть ли)\b"#, options: .regularExpression) != nil {
            return .question
        }
        if input.range(of: #"\b(открой|открыть|запусти|запустить|создай|создать|запиши|записать|выполни|выполнить)\b"#, options: .regularExpression) != nil {
            return .unclear
        }
        return .conversation
    }

    public static func requiresLocalRead(_ text: String) -> Bool {
        let value = text.lowercased()
        return ["процесс", "нагрузк", "использовани памяти", "свободно памяти", "свободного места", "уровень батареи", "установлен"].contains { value.contains($0) }
    }
}
