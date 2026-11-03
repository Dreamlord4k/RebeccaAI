import Foundation
import RebeccAICore

struct ChatLine: Identifiable {
    let id: UUID
    let role: String
    let text: String

    init(id: UUID = UUID(), role: String, text: String) {
        self.id = id; self.role = role; self.text = text
    }
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var input = ""
    @Published var lines: [ChatLine] = []
    @Published var message = ""
    @Published var announcement: String?
    @Published var streamedText = ""
    @Published var estimatedContext: Int?
    @Published var estimatedContextLimit: Int?
    @Published var requestModelName: String?
    @Published var lastTelemetry: OllamaTelemetry?
    @Published var speedHistory: [Double] = []
    @Published var busy = false
    @Published var canRetry = false
    @Published var websiteChoice: WebsiteChoiceRequired?
    @Published var websiteAddress = ""
    @Published var rememberWebsite = false
    var saveSiteAlias: ((String, String) async throws -> Void)?
    @Published var applicationChoice: ApplicationChoiceRequired?
    @Published var intentChoice = false
    private var pendingIntentText: String?
    private var lastRequestText = ""
    private var requestHasTools = false
    private var telemetryModelName: String?
    private let services: ToolServices
    private var history = ConversationHistory()
    private var task: Task<Void, Never>?

    init(services: ToolServices) { self.services = services }
    func send(intent: RequestIntent? = nil) {
        guard !busy else { return }
        applicationChoice = nil
        websiteChoice = nil
        let text = (intent == nil ? input : pendingIntentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        do { try ConversationHistory.validateUserText(text) }
        catch { message = error.localizedDescription; return }
        if !services.busy && !services.status.isEmpty {
            lines.append(ChatLine(role: "Инструмент", text: services.status))
            services.status = ""
        }
        let modelName = services.settings?.model.name ?? ModelSettings().name
        if let previous = telemetryModelName, previous != modelName {
            lastTelemetry = nil
            speedHistory.removeAll()
        }
        telemetryModelName = modelName
        input = ""
        streamedText = ""
        estimatedContext = nil
        estimatedContextLimit = nil
        requestModelName = nil
        canRetry = false
        lastRequestText = text
        requestHasTools = false
        if intent == nil {
            lines.append(ChatLine(role: "Вы", text: text))
        }
        intentChoice = false
        pendingIntentText = nil
        message = "Обрабатываю запрос…"
        busy = true
        services.onPoseChange?(.thinking)
        task = Task {
            defer { busy = false; task = nil }
            do {
                let response = try await services.chat(text: text, history: history, intent: intent, onStatus: { status in
                    self.message = status
                }, onDelta: { delta in
                    await self.appendDelta(delta)
                }, onToolEvent: { event in
                    await self.recordToolEvent(event)
                }, onEstimate: { estimate, limit, name in
                    await self.recordEstimate(estimate, limit: limit, name: name)
                }, onTelemetry: { telemetry in
                    await self.recordTelemetry(telemetry)
                })
                streamedText = ""
                lines.append(ChatLine(role: "Ответ", text: response.reply))
                do {
                    try history.append(response.turn)
                    message = services.logError
                }
                catch {
                    message = "Ответ получен, но этот ход не сохранён в истории: \(error.localizedDescription)"
                    await services.recordDiagnostic(error)
                }
                services.onPoseChange?(.speaking)
            } catch is IntentChoiceRequired {
                pendingIntentText = text
                intentChoice = true
                message = "Поговорить об этом или выполнить действие?"
                services.onPoseChange?(.idle)
            } catch let choice as WebsiteChoiceRequired {
                websiteChoice = choice
                websiteAddress = ""
                rememberWebsite = false
                message = choice.candidates.isEmpty ? "Укажите адрес сайта «\(choice.name)»." : "Выберите адрес сайта «\(choice.name)» или введите другой."
                if choice.historyUnavailable { message += " Некоторые источники истории недоступны." }
                services.onPoseChange?(.idle)
            } catch let choice as ApplicationChoiceRequired {
                applicationChoice = choice
                message = "Выберите приложение или отмените."
                services.onPoseChange?(.idle)
            } catch let partial as PartialExecutionError {
                preservePartialStream()
                canRetry = false
                message = partial.errorDescription ?? "Запрос остановлен. Проверьте журнал."
                services.onPoseChange?(partial.cancelled ? .idle : .error)
            } catch is CancellationError {
                preservePartialStream()
                canRetry = !requestHasTools
                message = "Запрос остановлен. Если были подтверждены действия, проверьте журнал."
                services.onPoseChange?(.idle)
            } catch {
                preservePartialStream()
                canRetry = !requestHasTools
                message = error.localizedDescription
                if !services.logError.isEmpty { message += "\n" + services.logError }
                services.onPoseChange?(.error)
            }
        }
    }
    private func appendDelta(_ delta: String) { streamedText += delta }
    private func recordEstimate(_ estimate: Int, limit: Int, name: String) {
        if let previous = telemetryModelName, previous != name {
            lastTelemetry = nil
            speedHistory.removeAll()
        }
        telemetryModelName = name
        estimatedContext = estimate
        estimatedContextLimit = limit
        requestModelName = name
    }
    private func recordTelemetry(_ telemetry: OllamaTelemetry) {
        lastTelemetry = telemetry
        if let speed = telemetry.tokensPerSecond {
            speedHistory.append(speed)
            if speedHistory.count > 30 { speedHistory.removeFirst(speedHistory.count - 30) }
        }
    }
    private func recordToolEvent(_ event: ChatToolEvent) {
        switch event {
        case let .started(id, name):
            requestHasTools = true
            lines.append(ChatLine(id: id, role: "Инструмент", text: "\(name): выполняется…"))
        case let .finished(id, name, result):
            let line = ChatLine(id: id, role: "Инструмент", text: "\(name): \(result)")
            if let index = lines.firstIndex(where: { $0.id == id }) { lines[index] = line }
            else { lines.append(line) }
        }
    }
    private func preservePartialStream() {
        guard !streamedText.isEmpty else { return }
        lines.append(ChatLine(role: "Ответ (не завершён)", text: streamedText))
        streamedText = ""
    }
    func retry() {
        guard canRetry, !busy else { return }
        input = lastRequestText
        send()
    }
    func cancelIntent() { intentChoice = false; pendingIntentText = nil; message = "Выбор отменён." }
    func chooseWebsite(_ candidate: TargetCandidate) {
        guard let choice = websiteChoice, choice.candidates.contains(candidate) else { return }
        websiteAddress = candidate.address
        submitWebsite(fromHistory: true)
    }
    func submitWebsite(fromHistory: Bool = false) {
        guard let choice = websiteChoice else { return }
        let address = websiteAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (try? DesktopLinkAction.validatedURL(address)) != nil else {
            message = "Укажите полный адрес HTTP или HTTPS."
            return
        }
        websiteChoice = nil
        Task {
            do {
                if rememberWebsite {
                    guard let saveSiteAlias else { throw SettingsStoreError.loadRequired }
                    try await saveSiteAlias(choice.name, address)
                }
                services.startSelectedWebsite(address: address, fromHistory: fromHistory)
                message = ""
            } catch { message = "Не удалось сохранить адрес: \(error.localizedDescription)" }
        }
    }
    func cancelWebsite() { websiteChoice = nil; message = "Выбор отменён." }
    func chooseApplication(_ candidate: TargetCandidate) {
        guard let choice = applicationChoice, choice.candidates.contains(candidate), let bundleID = candidate.bundleIdentifier else { return }
        applicationChoice = nil
        message = ""
        services.startSelectedApplication(arguments: ["name": .string(choice.name), "path": .string(candidate.address), "bundleId": .string(bundleID), "candidateId": .string(candidate.id)])
    }
    func cancelChoice() { applicationChoice = nil; message = "Выбор отменён." }
    func cancel() { task?.cancel() }
}
