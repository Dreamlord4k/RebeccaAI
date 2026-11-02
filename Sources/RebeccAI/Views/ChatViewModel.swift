import Foundation
import RebeccAICore

struct ChatLine: Identifiable {
    let id = UUID()
    let role: String
    let text: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var input = ""
    @Published var lines: [ChatLine] = []
    @Published var message = ""
    @Published var announcement: String?
    @Published var busy = false
    @Published var websiteChoice: WebsiteChoiceRequired?
    @Published var websiteAddress = ""
    @Published var rememberWebsite = false
    var saveSiteAlias: ((String, String) async throws -> Void)?
    @Published var applicationChoice: ApplicationChoiceRequired?
    @Published var intentChoice = false
    private var pendingIntentText: String?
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
        input = ""
        if intent == nil {
            lines = history.visibleMessages.map { ChatLine(role: $0.role == "user" ? "Вы" : "Ответ", text: $0.content) }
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
                let response = try await services.chat(text: text, history: history, intent: intent) { [weak self] status in
                    self?.message = status
                }
                lines.append(ChatLine(role: "Ответ", text: response.reply))
                do {
                    try history.append(response.turn)
                    lines = history.visibleMessages.map { ChatLine(role: $0.role == "user" ? "Вы" : "Ответ", text: $0.content) }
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
            } catch is CancellationError {
                message = "Запрос остановлен. Если были подтверждены действия, проверьте журнал."
                services.onPoseChange?(.idle)
            } catch {
                message = error.localizedDescription
                if !services.logError.isEmpty { message += "\n" + services.logError }
                services.onPoseChange?(.error)
            }
        }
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
