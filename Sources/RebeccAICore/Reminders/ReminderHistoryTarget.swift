import Foundation

/// A target confirmed by an actual Runner result in this conversation. It is
/// not a permission: the current user text must still contain an explicit
/// reminder action. Assistant prose and model proposals are never scanned.
public enum ReminderHistoryTarget {
    public static func last(in history: ConversationHistory) -> ReminderTarget? {
        for turn in history.turns.reversed() {
            for message in turn.reversed() where message.role == "tool" {
                guard let name = message.toolName,
                      name == "reminders_manage" || name == "reminders_list",
                      let data = message.content.data(using: .utf8),
                      let value = try? JSONDecoder().decode(ToolValue.self, from: data),
                      case let .object(fields) = value else { continue }
                if case let .object(item)? = fields["item"], let target = target(from: item) {
                    return target
                }
                if case let .array(items)? = fields["items"], items.count == 1,
                   case let .object(item) = items[0], let target = target(from: item) {
                    return target
                }
            }
        }
        return nil
    }

    private static func target(from object: [String: ToolValue]) -> ReminderTarget? {
        guard case let .string(id)? = object["id"], let uuid = UUID(uuidString: id) else { return nil }
        let revision: Int
        switch object["revision"] {
        case let .integer(value)?: revision = value
        default: return nil
        }
        let title: String
        switch object["title"] {
        case let .string(value)?: title = value
        default: title = ""
        }
        return ReminderTarget(itemID: uuid, revision: revision, title: title)
    }
}
