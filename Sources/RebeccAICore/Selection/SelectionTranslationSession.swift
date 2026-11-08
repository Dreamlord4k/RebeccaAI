import Foundation

@MainActor
public protocol SelectionCapturing {
    func capture() -> Result<SelectionSnapshot, SelectionCaptureFailure>
}

public enum SelectionFailure: Equatable, Sendable {
    case capture(SelectionCaptureFailure)
    case translation(SelectionTranslationError)

    public var message: String {
        switch self {
        case .capture(let failure): return failure.shortMessage
        case .translation(let failure): return failure.shortMessage
        }
    }
}

@MainActor
public final class SelectionTranslationSession {
    public enum State: Equatable, Sendable {
        case idle
        case capturing
        case translating
        case ready(SelectionTranslation)
        case failed(SelectionFailure)
    }

    public private(set) var state: State = .idle
    public var onStateChange: ((State) -> Void)?

    private let capture: any SelectionCapturing
    private let translate: @Sendable (SelectionSnapshot) async throws -> SelectionTranslation
    private var activeTask: Task<Void, Never>?
    private var requestID = UUID()
    private var pending: SelectionTranslation?

    public init(capture: any SelectionCapturing,
                translate: @escaping @Sendable (SelectionSnapshot) async throws -> SelectionTranslation) {
        self.capture = capture
        self.translate = translate
    }

    public var pendingResult: SelectionTranslation? { pending }

    /// One hotkey = one request. A new press cancels the old translation,
    /// captures a fresh selection and never lets a stale callback change UI.
    public func trigger() {
        requestID = UUID()
        let id = requestID
        pending = nil
        let previous = activeTask
        previous?.cancel()
        activeTask = nil
        state = .capturing
        notify()

        let captured = capture.capture()
        guard requestID == id else { return }
        switch captured {
        case .failure(let failure):
            state = .failed(.capture(failure))
            notify()
        case .success(let snapshot):
            state = .translating
            notify()
            let task = Task { [weak self] in
                await previous?.value
                guard let self, !Task.isCancelled, self.requestID == id else { return }
                do {
                    let result = try await self.translate(snapshot)
                    guard !Task.isCancelled, self.requestID == id else { return }
                    self.pending = result
                    self.state = .ready(result)
                    self.notify()
                } catch is CancellationError {
                    return
                } catch let error as SelectionTranslationError {
                    guard self.requestID == id else { return }
                    self.state = .failed(.translation(error))
                    self.notify()
                } catch {
                    guard self.requestID == id else { return }
                    self.state = .failed(.translation(.unavailable(error.localizedDescription)))
                    self.notify()
                }
            }
            activeTask = task
        }
    }

    /// Called by the chat opening path. Exactly one consumer gets the result.
    public func consumePending() -> SelectionTranslation? {
        guard let result = pending else { return nil }
        pending = nil
        if case .ready = state {
            state = .idle
            notify()
        }
        return result
    }

    /// New chat, new hotkey without a selection, or application exit.
    public func clear() {
        requestID = UUID()
        activeTask?.cancel()
        activeTask = nil
        pending = nil
        if state != .idle {
            state = .idle
            notify()
        }
    }

    private func notify() {
        onStateChange?(state)
    }
}
