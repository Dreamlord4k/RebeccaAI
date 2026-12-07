import Foundation
import RebeccAICore

private actor UnloadRecorder: OllamaUnloading {
    private(set) var names: [String] = []
    func unload(model: String) async throws { names.append(model) }
}

private actor RequestStart {
    private(set) var started = false
    func mark() { started = true }
}

private func waitUntil(_ predicate: @escaping () async -> Bool) async -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + 3
    while ProcessInfo.processInfo.systemUptime < deadline {
        if await predicate() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return false
}

private actor UnloadTransport: OllamaTransport {
    private(set) var request: URLRequest?
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        self.request = request
        return OllamaHTTPResponse(status: 200, data: Data("{}".utf8))
    }
}

func coordinatorChecks() async -> [(String, Bool)] {
    let recorder = UnloadRecorder()
    let coordinator = OllamaCoordinator(model: recorder, sleep: { _ in try await Task.sleep(for: .milliseconds(80)) })
    try? await Task.sleep(for: .milliseconds(100))
    let noBackground = await recorder.names.isEmpty
    let settings = ModelSettings()
    _ = try? await coordinator.run(settings: settings) { 1 }
    _ = try? await coordinator.run(settings: settings) { 2 }
    let oneUnload = await waitUntil { await recorder.names == [settings.name] }

    let cancellationRecorder = UnloadRecorder()
    let cancellationCoordinator = OllamaCoordinator(model: cancellationRecorder, sleep: { _ in try await Task.sleep(for: .milliseconds(80)) })
    let requestStart = RequestStart()
    let request = Task {
        try await cancellationCoordinator.run(settings: settings) {
            await requestStart.mark()
            try await Task.sleep(for: .seconds(5))
        }
    }
    let started = await waitUntil { await requestStart.started }
    var blocked = false
    do { _ = try await cancellationCoordinator.run(settings: settings) { 0 } }
    catch CoordinatorError.busy { blocked = true } catch {}
    let notDuringRequest = await cancellationRecorder.names.isEmpty
    var unloadBlocked = false
    do { try await cancellationCoordinator.unloadNow() } catch CoordinatorError.busy { unloadBlocked = true } catch {}
    request.cancel()
    var cancelled = false
    do { try await request.value } catch is CancellationError { cancelled = true } catch {}
    let unloadedAfterCancel = await waitUntil { await cancellationRecorder.names == [settings.name] }

    let transport = UnloadTransport()
    let client = try? OllamaClient(transport: transport)
    try? await client?.unload(model: settings.name)
    let http = await transport.request
    let body = http?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let explicitUnload = body?["model"] as? String == settings.name && body?["keep_alive"] as? Int == 0
        && (body?["messages"] as? [Any])?.isEmpty == true && body?["stream"] as? Bool == false
    return [
        ("Coordinator does not start model in background", noBackground),
        ("Coordinator resets idle timer and unloads once", oneUnload),
        ("Coordinator blocks concurrent requests and unloads after cancellation", started && blocked && notDuringRequest && cancelled && unloadedAfterCancel && unloadBlocked),
        ("Ollama unload sends keep_alive zero", explicitUnload),
    ]
}
