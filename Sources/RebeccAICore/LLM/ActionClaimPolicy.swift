import Foundation

/// Detects a model claiming a completed computer action. It is only used to reject
/// such a claim when no tool result backs it; it never authorizes an action.
public enum ActionClaimPolicy {
    private static let actionVerbs = [
        "записала", "записал", "открыла", "открыл", "создала", "создал", "сохранила", "сохранил",
        "передала", "передал", "запустила", "запустил", "выполнила", "выполнил", "нашла", "нашёл",
        "нашла", "удалила", "удалил", "добавила", "добавил", "изменила", "изменил",
        "переписала", "переписал", "заменила", "заменил", "обновила", "обновил",
        "дописала", "дописал", "поправила", "поправил", "вставила", "вставил",
        "скопировала", "скопировал", "проверила", "проверил",
    ]

    public static func claimsPerformed(_ text: String) -> Bool {
        let value = text.lowercased()
        if value.contains("не ") || value.contains("не могу") { return false }
        if value.contains("готово") { return true }
        return actionVerbs.contains { value.contains($0) }
    }
}
