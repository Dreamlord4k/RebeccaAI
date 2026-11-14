import Foundation
import RebeccAICore
import SwiftUI

@MainActor
final class VoiceChatController: ObservableObject {
    @Published private(set) var state: AudioCaptureState = .idle
    @Published private(set) var level: Float = 0
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var notice: String?
    @Published private(set) var available = false

    private let runtime: VoiceRuntime?
    private let session: AudioCaptureSession?
    private var text: Binding<String>?
    private var chatID: (() -> UUID)?
    var inputSelection = NSRange(location: 0, length: 0)
    var pressing = false
    var didLock = false
    private var draft: VoiceDraftSession?
    private var baseChatID: UUID?
    private var releasePending = false
    private var startAfterFinalize = false
    private var startedAt: Date?
    private var timerTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?

    init(runtime: VoiceRuntime? = VoiceRuntime()) {
        self.available = runtime != nil
        self.runtime = runtime
        self.session = runtime?.session
        if let session {
            eventTask = Task { [weak self] in
                for await event in session.events {
                    await self?.handle(event)
                }
            }
        }
    }

    deinit {
        timerTask?.cancel()
        eventTask?.cancel()
    }

    func bind(text: Binding<String>, chatID: @escaping () -> UUID) {
        self.text = text
        self.chatID = chatID
    }

    var isActive: Bool {
        switch state {
        case .requestingPermission, .recording, .locked, .finalizing:
            return true
        case .idle, .error:
            return false
        }
    }

    var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    var isLocked: Bool {
        if case .locked = state { return true }
        return false
    }

    /// Capture is active in either hold or locked mode.
    var isCapturing: Bool { isRecording || isLocked }

    var statusText: String {
        switch state {
        case .idle: return available ? "Диктовка" : "Диктовка недоступна"
        case .requestingPermission: return "Готовлю микрофон…"
        case .recording: return "Запись"
        case .locked: return "Зафиксировано"
        case .finalizing: return "Распознаю…"
        case .error(let failure): return Self.message(for: failure)
        }
    }

    var elapsedText: String {
        let seconds = max(0, Int(elapsed))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func beginStart() {
        releasePending = false
        startAfterFinalize = false
    }

    func start() async {
        guard let session, let text else { return }
        if case .finalizing = state {
            startAfterFinalize = true
            notice = "Завершаю предыдущую запись…"
            return
        }
        if case .error = state {
            await session.reset()
            state = .idle
        }
        guard case .idle = state else { return }
        notice = nil
        let currentChat = chatID?() ?? UUID()
        let selected = inputSelection
        let length = (text.wrappedValue as NSString).length
        let lower = max(0, min(selected.location, length))
        let upper = max(lower, min(selected.location + selected.length, length))
        guard let requestID = await session.start(owner: .dictation) else { return }
        Task { await runtime?.prewarm() }
        draft = VoiceDraftSession(requestID: requestID, chatID: currentChat,
                                  baseText: text.wrappedValue,
                                  selection: lower..<upper)
        baseChatID = currentChat
        startedAt = Date()
        elapsed = 0
        startTimer()
        if releasePending {
            releasePending = false
            await session.stop()
        }
    }

    /// The user released the mic while permission/engine startup was still in
    /// progress. Do not cancel silently: let startup finish, then finalize.
    func releaseWhileStarting() {
        releasePending = true
    }

    func lock() async {
        guard isRecording else { return }
        await session?.lock()
    }

    func stop() async {
        guard isActive else { return }
        await session?.stop()
    }

    func cancel() async {
        releasePending = false
        startAfterFinalize = false
        if var draft {
            let sameChat = draft.chatID == chatID?()
            let restored = draft.cancel()
            self.draft = nil
            if sameChat {
                write(restored)
            } else {
                notice = "Черновик не изменён: чат сменился."
            }
        }
        self.draft = nil
        timerTask?.cancel()
        timerTask = nil
        await session?.cancel()
        notice = nil
        state = .idle
    }

    func handleEscape() -> Bool {
        guard isActive else { return false }
        Task { await cancel() }
        return true
    }

    func noteManualEdit(_ newText: String) {
        guard draft != nil else { return }
        draft?.noteManualEdit(newText)
    }

    func cancelIfActive() {
        guard isActive else { return }
        Task { await cancel() }
    }

    func shutdown() async {
        timerTask?.cancel()
        timerTask = nil
        eventTask?.cancel()
        eventTask = nil
        await runtime?.shutdown()
    }

    /// Synchronous app-termination path: stop audio and kill the child server.
    func shutdownNow() {
        timerTask?.cancel()
        timerTask = nil
        eventTask?.cancel()
        eventTask = nil
        runtime?.terminateNow()
    }

    private func handle(_ event: AudioCaptureEvent) async {
        switch event {
        case .stateChanged(let newState):
            state = newState
            if case .idle = newState {
                timerTask?.cancel()
                timerTask = nil
                if startAfterFinalize {
                    startAfterFinalize = false
                    Task { await self.start() }
                }
            }
        case .requestStarted:
            break
        case .level(let value):
            level = value
        case .partial(let transcript):
            guard var draft, draft.chatID == chatID?() else { return }
            if let updated = draft.apply(text: transcript.text,
                                         requestID: transcript.requestID,
                                         chatID: draft.chatID) {
                self.draft = draft
                write(updated)
            }
        case .final(let transcript):
            guard var draft else { return }
            guard draft.chatID == chatID?() else {
                notice = "Текст не вставлен: чат сменился."
                self.draft = nil
                return
            }
            let updated = draft.apply(text: transcript.text,
                                      requestID: transcript.requestID,
                                      chatID: draft.chatID, isFinal: true)
            if let updated {
                self.draft = draft
                write(updated)
                notice = "Диктовка вставлена в черновик."
            } else {
                notice = "Не удалось вставить диктовку: черновик изменён."
            }
            self.draft = nil
        case .failure(let failure):
            notice = Self.message(for: failure)
            draft = nil
            timerTask?.cancel()
            timerTask = nil
        case .conflict:
            notice = "Микрофон уже занят другой записью."
        case .deadlineWarning(let seconds):
            notice = "До остановки диктовки \(Int(seconds)) с."
        case .deadlineReached:
            notice = "Лимит диктовки 5 минут: завершаю."
        case .overflow(let dropped):
            notice = "Не успело распознаться \(dropped) кадров."
        case .cancelled:
            if var draft {
                let sameChat = draft.chatID == chatID?()
                let restored = draft.cancel()
                self.draft = nil
                if sameChat {
                    write(restored)
                } else {
                    notice = "Черновик не изменён: чат сменился."
                }
            }
            self.draft = nil
            notice = nil
            timerTask?.cancel()
            timerTask = nil
        }
    }

    private func write(_ value: String) {
        text?.wrappedValue = value
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let startedAt = self.startedAt else { return }
                self.elapsed = Date().timeIntervalSince(startedAt)
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private static func message(for failure: CaptureFailure) -> String {
        switch failure {
        case .permissionDenied: return "Нет доступа к микрофону."
        case .permissionRestricted: return "Микрофон ограничен системной политикой."
        case .permissionRevoked: return "Доступ к микрофону отозван."
        case .deviceUnavailable: return "Микрофон отключён."
        case .interrupted: return "Запись прервана."
        case .deadlineExceeded: return "Лимит диктовки 5 минут."
        case .finalizationTimedOut: return "Не удалось завершить распознавание."
        case .engineUnavailable: return "Локальный ASR недоступен."
        case .microphoneUnavailable: return "Не удалось открыть микрофон. Попробуй ещё раз."
        case .cancelled: return "Диктовка отменена."
        }
    }
}
