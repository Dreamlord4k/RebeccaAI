import Foundation
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, String, String)
}

struct ReportedToolRunner: ToolInvoking {
    let runner: ToolRunner
    let report: @Sendable (ChatToolEvent) async -> Void
    var confirmed: @Sendable (String, [String: ToolValue], ToolValue) async -> Void = { _, _, _ in }

    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        let id = UUID()
        await report(.started(id, name))
        do {
            let result = try await runner.invoke(name: name, arguments: arguments, source: source, context: context)
            let data = try? JSONEncoder().encode(result)
            let text = data.map { String(decoding: $0, as: UTF8.self) } ?? "Результат недоступен"
            let display = String(text.prefix(1500)) + (text.count > 1500 ? "…" : "")
            await report(.finished(id, name, display))
            await confirmed(name, arguments, result)
            return result
        } catch let choice as WebsiteChoiceRequired {
            await report(.finished(id, name, "Требуется выбор адреса."))
            throw choice
        } catch let choice as ApplicationChoiceRequired {
            await report(.finished(id, name, "Требуется выбор приложения."))
            throw choice
        } catch {
            await report(.finished(id, name, "Ошибка: \(error.localizedDescription)"))
            throw error
        }
    }
}
