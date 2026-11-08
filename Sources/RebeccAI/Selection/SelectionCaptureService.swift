import Foundation
import RebeccAICore

@MainActor
struct SelectionCaptureService: SelectionCapturing {
    func capture() -> Result<SelectionSnapshot, SelectionCaptureFailure> {
        let probe = AXSelectionReader.read()
        if probe.isOwnApplication { return .failure(.ownApplication) }
        guard probe.trusted else { return .failure(.accessibilityDenied) }
        if probe.secureInput { return .failure(.secureInput) }
        if probe.isSecureField { return .failure(.protectedField) }

        if let selected = probe.selectedText, !selected.isEmpty,
           ProcessInfo.processInfo.environment["REBECCAI_FORCE_COPY"] != "1" {
            guard probe.frontmostMatchesFocus else { return .failure(.focusChanged) }
            let text = SelectionText.normalize(selected)
            guard !text.isEmpty else { return .failure(.noSelection) }
            return .success(SelectionSnapshot(text: text, source: .accessibility,
                                              appName: probe.frontmostName,
                                              bundleID: probe.frontmostBundleID))
        }

        guard probe.frontmostMatchesFocus else { return .failure(.focusChanged) }
        guard probe.selectedRangeLength > 0 else { return .failure(.noSelection) }

        switch PasteboardFallback.copy(probe: probe) {
        case .success(let text):
            return .success(SelectionSnapshot(text: text, source: .copyFallback,
                                              appName: probe.frontmostName,
                                              bundleID: probe.frontmostBundleID))
        case .failure(let failure):
            return .failure(failure)
        }
    }
}
