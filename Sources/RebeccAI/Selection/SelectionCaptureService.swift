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

        if let selected = probe.selectedText, !selected.isEmpty {
            guard probe.frontmostMatchesFocus else { return .failure(.focusChanged) }
            let text = SelectionText.normalize(selected)
            guard !text.isEmpty else { return .failure(.noSelection) }
            return .success(SelectionSnapshot(text: text, source: .accessibility,
                                              appName: probe.frontmostName,
                                              bundleID: probe.frontmostBundleID))
        }

        guard probe.frontmostMatchesFocus else { return .failure(.focusChanged) }
        // Cmd+C cannot prove whether the new pasteboard value came from this
        // selection or from another writer. A same-length foreign copy would be
        // translated and the newer clipboard overwritten, so the product never
        // sends Cmd+C. Only AX-provided text is accepted.
        if probe.selectedRangeLength > 0 { return .failure(.fallbackDisabled) }
        return .failure(.noSelection)
    }
}
