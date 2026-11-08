import Foundation
import RebeccAICore

@MainActor
private final class FakeSelectionCapture: SelectionCapturing {
    var results: [Result<SelectionSnapshot, SelectionCaptureFailure>]
    init(_ results: [Result<SelectionSnapshot, SelectionCaptureFailure>]) { self.results = results }
    func capture() -> Result<SelectionSnapshot, SelectionCaptureFailure> {
        guard !results.isEmpty else { return .failure(.noSelection) }
        return results.removeFirst()
    }
}

@MainActor
private func waitForSession(_ predicate: () -> Bool) async -> Bool {
    for _ in 0..<300 {
        if predicate() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return predicate()
}

@MainActor
func selectionSessionChecks() async -> [(String, Bool)] {
    let first = SelectionSnapshot(text: "first", source: .accessibility,
                                  appName: "Test", bundleID: "test")
    let second = SelectionSnapshot(text: "second", source: .accessibility,
                                   appName: "Test", bundleID: "test")
    let firstResult = SelectionTranslation(source: "first", text: "первый", target: .russian,
                                           appName: "Test", bundleID: "test")
    let secondResult = SelectionTranslation(source: "second", text: "второй", target: .russian,
                                            appName: "Test", bundleID: "test")

    let successCapture = FakeSelectionCapture([.success(first)])
    let success = SelectionTranslationSession(capture: successCapture) { _ in firstResult }
    success.trigger()
    let successReady = await waitForSession { success.state == .ready(firstResult) }
    let consumed = success.consumePending()
    let consumedOnce = success.consumePending() == nil && success.state == .idle

    let failureCapture = FakeSelectionCapture([.failure(.noSelection)])
    final class Flag: @unchecked Sendable { var value = false }
    let translatedFailureFlag = Flag()
    let failure = SelectionTranslationSession(capture: failureCapture) { _ in
        translatedFailureFlag.value = true
        return firstResult
    }
    failure.trigger()
    let failedAsExpected = failure.state == .failed(.capture(.noSelection)) && !translatedFailureFlag.value

    let staleCapture = FakeSelectionCapture([.success(first), .success(second)])
    let stale = SelectionTranslationSession(capture: staleCapture) { snapshot in
        if snapshot.text == "first" {
            try? await Task.sleep(for: .milliseconds(120))
            return firstResult
        }
        try? await Task.sleep(for: .milliseconds(10))
        return secondResult
    }
    stale.trigger()
    try? await Task.sleep(for: .milliseconds(20))
    stale.trigger()
    let staleReady = await waitForSession { stale.state == .ready(secondResult) }
    let stalePending = stale.pendingResult == secondResult

    let busyCapture = FakeSelectionCapture([.success(first)])
    let busy = SelectionTranslationSession(capture: busyCapture) { _ in
        throw SelectionTranslationError.busy
    }
    busy.trigger()
    let busyFailed = await waitForSession { busy.state == .failed(.translation(.busy)) }

    let clearCapture = FakeSelectionCapture([.success(first)])
    let cleared = SelectionTranslationSession(capture: clearCapture) { _ in
        try? await Task.sleep(for: .milliseconds(100))
        return firstResult
    }
    cleared.trigger()
    try? await Task.sleep(for: .milliseconds(10))
    cleared.clear()
    let clearedEmpty = cleared.pendingResult == nil && cleared.state == .idle

    return [
        ("selection session returns one pending result and consumes it once",
         successReady && consumed == firstResult && consumedOnce),
        ("selection session refuses before translation", failedAsExpected),
        ("selection session ignores a stale earlier translation",
         staleReady && stalePending),
        ("selection session maps a busy model distinctly", busyFailed),
        ("selection session clears pending and active work", clearedEmpty),
    ]
}
