import Foundation
import RebeccAICore

private enum SelectionProbe: Tool {
    static let definition = ToolDefinition(name: "selection_probe", description: "Test probe.", fields: [], risk: .read)
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { .string("probe") }
}

private actor SelectionRunner: ToolInvoking {
    var names: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        names.append(name)
        return .object(["status": .string("launched"), "urlDispatched": .boolean(true)])
    }
}

private actor SelectionModel: OllamaChatting {
    let tool: String?
    var schemas: [[String]] = []
    var requests = 0
    init(tool: String? = nil) { self.tool = tool }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        schemas.append(tools.compactMap { value -> String? in
            guard case let .object(root) = value, case let .object(function)? = root["function"],
                  case let .string(name)? = function["name"] else { return nil }
            return name
        })
        if requests == 1, let tool {
            return OllamaMessage(role: "assistant", content: "",
                                 toolCalls: [.init(function: .init(name: tool, arguments: [:]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}

func toolSelectionChecks() async -> [(String, Bool)] {
    let registry = ToolRegistry(Array(ToolRegistry.builtins.tools.values) + [RegisteredTool(SelectionProbe.self)])
    let visibleNames = Set(registry.tools.values.filter { $0.definition.modelVisible }.map(\.definition.name))

    let all = ToolSelector.names(mode: .all, registry: registry, context: ToolContext(),
                                 route: .action, text: "Сделай пробу", legacyPlan: [])
    let conversation = ToolSelector.names(mode: .all, registry: registry, context: ToolContext(),
                                          route: .conversation, text: "Привет", legacyPlan: ["read_text"])
    let question = ToolSelector.names(mode: .all, registry: registry, context: ToolContext(),
                                      route: .question, text: "Сколько RAM?", legacyPlan: ["read_text", "write_text"])
    let selector = all.contains("selection_probe")
        && conversation.isEmpty
        && question == ["read_text"]
        && all.contains("write_text") && all.contains("open_url") && all.contains("run_shell")

    let runner = SelectionRunner()
    let model = SelectionModel(tool: "selection_probe")
    let loop = ToolLoop(model: model, runner: runner, registry: registry, selectionMode: .all)
    let result = try? await loop.run(text: "Сделай пробу", history: ConversationHistory(),
                                     settings: ModelSettings(), context: ToolContext())
    let calls = await runner.names
    let schemas = await model.schemas
    let registered = result?.reply == "Готово." && calls == ["selection_probe"]
        && schemas.first?.contains("selection_probe") == true

    let chatModel = SelectionModel()
    _ = try? await ToolLoop(model: chatModel, runner: runner, registry: registry, selectionMode: .all)
        .run(text: "Привет", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let chatSchemas = await chatModel.schemas
    let chatHidden = chatSchemas.first?.isEmpty == true

    let fastRunner = SelectionRunner()
    let fastModel = SelectionModel()
    let fast = try? await ToolLoop(model: fastModel, runner: fastRunner, registry: registry, selectionMode: .all)
        .run(text: "Открой https://example.com", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let fastCalls = await fastRunner.names
    let fastPath = fast?.reply.contains("Ссылка передана браузеру") == true
        && fastCalls == ["open_site"]

    var largeContext = ModelSettings()
    largeContext.contextTokens = 8192
    let budgetModel = SelectionModel(tool: "selection_probe")
    let budgetResult = try? await ToolLoop(model: budgetModel, runner: runner, registry: registry, selectionMode: .all)
        .run(text: "Сделай пробу", history: ConversationHistory(), settings: largeContext, context: ToolContext())
    let budgetSchemas = await budgetModel.schemas
    let budgetKeepsAll = budgetResult != nil && budgetSchemas.first?.contains("write_text") == true
        && budgetSchemas.first?.contains("selection_probe") == true

    let filesOnly = ToolSelector.names(mode: .groups, registry: registry, context: ToolContext(),
                                       route: .action, text: "Создай файл /tmp/x", legacyPlan: [])
    let compound = ToolSelector.names(mode: .groups, registry: registry, context: ToolContext(),
                                      route: .action, text: "Открой https://example.com и создай файл /tmp/x", legacyPlan: [])
    let broad = ToolSelector.names(mode: .groups, registry: registry, context: ToolContext(),
                                   route: .action,
                                   text: "Создай файл, открой https://example.com, покажи процессы и выполни shell",
                                   legacyPlan: [])
    let quoted = ToolSelector.names(mode: .groups, registry: registry, context: ToolContext(),
                                    route: .action, text: "Прочитай «запусти shell»", legacyPlan: [])
    let unknown = ToolSelector.names(mode: .groups, registry: registry, context: ToolContext(),
                                     route: .action, text: "Сделай непонятное", legacyPlan: [])
    let negative = ToolSelector.names(mode: .groups, registry: registry, context: ToolContext(),
                                      route: .conversation, text: "Не создавай файл", legacyPlan: [])
    let groupsWork = filesOnly.contains("write_text") && filesOnly.contains("read_text")
        && !filesOnly.contains("open_site")
        && compound.contains("write_text") && compound.contains("open_url")
        && broad == all && quoted == all && unknown == all && negative.isEmpty

    let groupModel = SelectionModel(tool: "selection_probe")
    let groupLoop = ToolLoop(model: groupModel, runner: runner, registry: registry, selectionMode: .groups)
    let groupResult = try? await groupLoop.run(
        text: "Создай файл, открой https://example.com, покажи процессы и выполни shell",
        history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let groupSchemas = await groupModel.schemas
    let groupBudget = groupResult != nil && groupSchemas.first?.contains("write_text") == true
        && groupSchemas.first?.contains("selection_probe") == true

    var denseVault = ObsidianSettings()
    denseVault.vaultPath = "/Users/example/Documents/Очень длинное имя хранилища/Obsidian"
    denseVault.vaultName = "Очень длинное имя хранилища"
    let densePrompt = ConversationPrompt.compactActionFallback(
        speechStyle: String(repeating: "дерзкая манера речи ", count: 30),
        identity: String(repeating: "Ты локальный персонаж с длинной предысторией. ", count: 20),
        userName: "Пользователь",
        obsidian: denseVault,
        availableTools: visibleNames,
        requiresAction: true)
    let denseTokens = (try? ConversationHistory.estimateRequestTokens(
        messages: [OllamaMessage(role: "system", content: densePrompt), OllamaMessage(role: "user", content: "/tmp/x")],
        tools: ToolRegistry(registry.tools.values.filter { visibleNames.contains($0.definition.name) }).ollamaSchemas(compact: true))) ?? -1
    let denseFits = denseTokens > 0 && denseTokens < 8192 - 2048

    return [
        ("compact action prompt and all schemas fit the action budget", denseFits),
        ("B groups preserve dependencies and expand on broad or quoted input", groupsWork),
        ("B expansion keeps the full set under budget", groupBudget),
        ("A selector depends on registry and mode, not keywords", selector),
        ("A new registry tool reaches the model without a ToolLoop branch", registered),
        ("A conversation hides all schemas", chatHidden),
        ("A keeps the explicit fast path", fastPath),
        ("A keeps every tool under the default context budget", budgetKeepsAll),
    ]
}
