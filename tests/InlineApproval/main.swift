import Foundation
import RebeccAICore

@main struct Checks {
    @MainActor static func waitForRequest(_ coordinator: ApprovalCoordinator) async throws {
        for _ in 0..<100 {
            if coordinator.inlineRequest != nil { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        fatalError("approval was not presented")
    }

    @MainActor static func main() async throws {
        let coordinator = ApprovalCoordinator()
        coordinator.inlineEnabled = true
        func request() -> ApprovalRequest {
            ApprovalRequest(id: UUID(), name: "run_shell", risk: .shell,
                            arguments: ["command": .string("printf ok"), "explanation": .string("Проверка")],
                            preview: "printf ok", source: .llm,
                            resultOrigins: [ToolResultOrigin(tool: "read_text", target: "/tmp/example")])
        }
        let allowed = Task { try await coordinator.approve(request()) }
        try await waitForRequest(coordinator)
        precondition(coordinator.inlineRequest?.resultOrigins.first?.target == "/tmp/example")
        coordinator.allowInline()
        coordinator.allowInline()
        let wasAllowed = try await allowed.value
        precondition(wasAllowed && coordinator.inlineRequest == nil)

        let denied = Task { try await coordinator.approve(request()) }
        try await waitForRequest(coordinator)
        coordinator.cancelInline()
        let wasAllowedAfterCancel = try await denied.value
        precondition(!wasAllowedAfterCancel && coordinator.inlineRequest == nil)

        let cancelled = Task { try await coordinator.approve(request()) }
        try await waitForRequest(coordinator)
        let staleID=coordinator.inlineRequest!.id
        cancelled.cancel()
        do { _ = try await cancelled.value; preconditionFailure("cancelled approval accepted") }
        catch is CancellationError {}
        precondition(coordinator.inlineRequest == nil)
        let newer=Task { try await coordinator.approve(request()) }
        try await waitForRequest(coordinator)
        coordinator.allowInline(id:staleID)
        coordinator.cancelInline(id:staleID)
        precondition(coordinator.inlineRequest != nil,"stale UI callback resolved another request")
        let currentID=coordinator.inlineRequest!.id
        coordinator.cancelInline(id:currentID)
        let newerAllowed=try await newer.value
        precondition(!newerAllowed)
        print("PASS: stale approval callbacks cannot resolve a newer request")
        print("PASS: inline approval origin, allow once, decline and cancellation")
    }
}
