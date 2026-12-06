import Foundation
import RebeccAICore

struct MemoryManagementEntry: Identifiable {
    let id: UUID
    let text: String
    let kind: String
    let revision: Int
    let scope: MemoryScope
}

@MainActor final class MemoryManagementModel: ObservableObject {
    @Published private(set) var hasLoaded=false
    @Published var entries: [MemoryManagementEntry] = []
    @Published var editing: UUID?
    @Published var draft = ""
    @Published var enabled = true
    @Published var revision = 0
    @Published var busy = false
    @Published var error = ""
    @Published var notice = ""
    private let tools: ToolServices
    init(tools: ToolServices) { self.tools = tools }

    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        await refresh()
    }

    func perform(_ intent: MemoryIntent) async {
        guard !busy else { return }
        busy = true; error = ""; notice = ""
        defer { busy = false }
        do {
            _ = try await tools.manageMemory(intent, revision: revision)
            switch intent {
            case .forgetRecord:
                notice = "Запись удалена. Текст старой переписки остаётся; для исключения его из контекста начни новый чат."
            case .clear:
                notice = "Память очищена. Текст старой переписки остаётся; для исключения его из контекста начни новый чат."
            default: break
            }
            await refresh()
        } catch ToolRunnerError.denied { notice = "Действие отменено." }
        catch { self.error = "Не удалось изменить память: \(error.localizedDescription)" }
    }

    private func refresh() async {
        do {
            let value = try await tools.manageMemory(.show)
            guard case let .object(root) = value, case let .boolean(enabled)? = root["enabled"],
                  case let .integer(revision)? = root["revision"], case let .array(values)? = root["records"] else { throw MemoryToolError.unavailable }
            let records: [MemoryManagementEntry] = try values.map { value in
                guard case let .object(fields) = value, case let .string(rawID)? = fields["id"], let id = UUID(uuidString: rawID),
                      case let .string(text)? = fields["text"], case let .string(kind)? = fields["kind"],
                      case let .integer(revision)? = fields["revision"] else { throw MemoryToolError.unavailable }
                let scope: MemoryScope
                if case let .string(topic)? = fields["topic"] { scope = .topic(topic) } else { scope = .global }
                return MemoryManagementEntry(id: id, text: text, kind: kind, revision: revision, scope: scope)
            }
            self.hasLoaded=true; self.entries = records; self.enabled = enabled; self.revision = revision; error = ""
        } catch { self.hasLoaded=false; self.error = "Не удалось открыть память: \(error.localizedDescription)" }
    }
}
