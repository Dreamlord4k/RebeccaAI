import Foundation
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, PresentationResult)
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
            await report(.finished(id, ToolPresentation.result(name: name, arguments: arguments, value: result)))
            await confirmed(name, arguments, result)
            return result
        } catch let choice as WebsiteChoiceRequired {
            await report(.finished(id, PresentationResult(summary: "Нужно выбрать адрес сайта.",
                                                         outcome: .needsClarification,
                                                         detail: "Показаны варианты в чате.")))
            throw choice
        } catch let choice as ApplicationChoiceRequired {
            await report(.finished(id, PresentationResult(summary: "Нужно выбрать приложение.",
                                                         outcome: .needsClarification,
                                                         detail: "Показаны варианты в чате.")))
            throw choice
        } catch {
            await report(.finished(id, ToolPresentation.failure(name: name, arguments: arguments, error: error)))
            throw error
        }
    }
}
