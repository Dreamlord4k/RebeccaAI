import Foundation
import RebeccAICore

private actor RoutingModel: OllamaChatting {
    var messages: [OllamaMessage] = []
    var schemas: [ToolValue] = []
    var temperature: Double?
    let malicious: Bool
    init(malicious: Bool = false) { self.malicious = malicious }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        self.messages = messages; schemas = tools; temperature = settings.temperature
        if malicious { return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_app_named", arguments: ["name": .string("Telegram")]))]) }
        return OllamaMessage(role: "assistant", content: "Ответ")
    }
}
private actor RoutingRunner: ToolInvoking {
    var calls = 0
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        calls += 1; return .null
    }
}
private actor TransitionModel: OllamaChatting {
    var requests: [[OllamaMessage]] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests.append(messages)
        if requests.count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "top_processes", arguments: ["sort": .string("cpu"), "limit": .integer(3)]))])
        }
        return OllamaMessage(role: "assistant", content: "Вот процессы.")
    }
}
private actor TransitionRunner: ToolInvoking {
    var names: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name); return .object(["processes": .array([])])
    }
}
func requestRoutingChecks() async -> [(String, Bool)] {
    var vault = ObsidianSettings(); vault.vaultPath = "/private/example/vault"; vault.vaultName = "Test"
    let model = RoutingModel(), runner = RoutingRunner()
    let result = try? await ToolLoop(model: model, runner: runner).run(text: "Что за фильм про приложение?", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: vault), speechStyle: "Тестовый стиль")
    let messages = await model.messages, schemas = await model.schemas
    let chatTemperature = await model.temperature
    let malicious = RoutingModel(malicious: true)
    var rejected = false
    do { _ = try await ToolLoop(model: malicious, runner: runner).run(text: "Как открыть Telegram?", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: vault)) }
    catch ToolLoopError.invalidModelReply { rejected = true } catch {}
    let calls = await runner.calls
    var scene = ConversationHistory()
    try? scene.append([OllamaMessage(role: "user", content: "Мы на крыше"), OllamaMessage(role: "assistant", content: "Смотрим на огни")])
    let transitionModel = TransitionModel(), transitionRunner = TransitionRunner()
    let transition = try? await ToolLoop(model: transitionModel, runner: transitionRunner).run(text: "Хватит игры, покажи топ процессов", history: scene, settings: ModelSettings(), context: ToolContext())
    let transitionNames = await transitionRunner.names, transitionMessages = await transitionModel.requests
    let plainModel = RoutingModel()
    _ = try? await ToolLoop(model: plainModel, runner: runner).run(text: "Привет", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(), speechStyle: "Уникальный стиль", conversationGuidance: "Уникальная манера", personaEnabled: false)
    let plainMessages = await plainModel.messages
    let systemModel = RoutingModel()
    _ = try? await ToolLoop(model: systemModel, runner: runner).run(text: "Какие процессы потребляют память?", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let systemSchemas = await systemModel.schemas
    let actionTemperature = await systemModel.temperature
    let names = systemSchemas.compactMap { schema -> String? in
        guard case let .object(root) = schema, case let .object(function)? = root["function"], case let .string(name)? = function["name"] else { return nil }
        return name
    }
    var siteChoice = false
    do { _ = try await ToolLoop(model: RoutingModel(), runner: runner).run(text: "Можешь открыть сайт неизвестный", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch let choice as WebsiteChoiceRequired { siteChoice = choice.name == "неизвестный" } catch {}
    return [
        ("conversation hides tools and private vault and preserves style", result?.reply == "Ответ" && schemas.isEmpty && !messages.contains(where: { $0.content.contains(vault.vaultPath) }) && messages.first?.content.contains("Тестовый стиль") == true && chatTemperature == 0.7),
        ("question cannot execute injected model tool", rejected && calls == 0),
        ("role exit retains dialogue and invokes process tool", transition?.reply == "Вот процессы." && transitionNames == ["top_processes"] && transitionMessages.first?.contains(where: { $0.content == "Смотрим на огни" }) == true),
        ("conversation persona can be disabled", !plainMessages.contains(where: { $0.content.contains("Уникальный стиль") || $0.content.contains("Уникальная манера") })),
        ("system question has read-only process tools", names.contains("top_processes") && !names.contains("run_shell") && !names.contains("write_text") && actionTemperature == 0.1),
        ("polite site request asks for unknown address", siteChoice),
    ]
}
