import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class ApprovalCoordinator: NSObject, ToolApprover, NSWindowDelegate, ObservableObject {
    private var panel: NSPanel?
    private var pending: (UUID, CheckedContinuation<Bool, Error>)?
    @Published private(set) var inlineRequest: ApprovalRequest?
    var inlineEnabled = false
    var palette: CharacterPalette?

    func approve(_ request: ApprovalRequest) async throws -> Bool {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()); return }
                guard pending == nil else { continuation.resume(throwing: ApprovalError.busy); return }
                pending = (request.id, continuation)
                if inlineEnabled && request.source == .llm {
                    inlineRequest = request
                    return
                }
                let area=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800)
                let size=NSSize(width:min(Redesign.enabled ? 360 : 520,area.width),height:min(Redesign.enabled ? ApprovalView.preferredHeight(for:request) : 400,area.height))
                let window = ApprovalPanel(contentRect:NSRect(origin:area.origin,size:size),
                    styleMask:Redesign.enabled ? [.borderless,.closable] : [.titled,.closable],backing:.buffered,defer:false)
                if Redesign.enabled { window.isOpaque=false; window.backgroundColor = .clear }
                window.title = "Подтверждение действия"
                window.isReleasedWhenClosed = false
                window.level = .floating
                window.hidesOnDeactivate = false
                window.delegate = self
                window.contentView = NSHostingView(rootView: ApprovalView(
                    request: request,
                    allow: { [weak self] in self?.resolve(id: request.id, result: .success(true)) },
                    cancel: { [weak self] in self?.resolve(id: request.id, result: .success(false)) },
                    theme: InterfaceTheme(palette: palette)
                ))
                panel = window
                window.center()
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        } onCancel: {
            Task { @MainActor in self.resolve(id: request.id, result: .failure(CancellationError())) }
        }
    }

    func allowInline() {
        if let request=inlineRequest { allowInline(id:request.id) }
    }
    func allowInline(id:UUID) {
        guard inlineRequest?.id == id else { return }
        resolve(id:id,result:.success(true))
    }
    func cancelInline() {
        if let request=inlineRequest { cancelInline(id:request.id) }
    }
    func cancelInline(id:UUID) {
        guard inlineRequest?.id == id else { return }
        resolve(id:id,result:.success(false))
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === panel else { return true }
        if let pending { resolve(id: pending.0, result: .success(false)) }
        return false
    }

    private func resolve(id: UUID, result: Result<Bool, Error>) {
        guard let pending, pending.0 == id else { return }
        self.pending = nil
        inlineRequest = nil
        panel?.orderOut(nil)
        panel = nil
        pending.1.resume(with: result)
    }
}

private enum ApprovalError: Error, LocalizedError {
    case busy
    var errorDescription: String? { "Дождитесь завершения текущего подтверждения." }
}

private final class ApprovalPanel:NSPanel { override var canBecomeKey:Bool { true } }
