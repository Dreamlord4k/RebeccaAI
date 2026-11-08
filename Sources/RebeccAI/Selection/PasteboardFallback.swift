import AppKit
import Carbon.HIToolbox
import RebeccAICore

private struct PasteboardSnapshot {
    let changeCount: Int
    let items: [[NSPasteboard.PasteboardType: Data]]
    let totalBytes: Int
}

private enum PasteboardSnapshotError: Error {
    case tooManyItems
    case tooManyTypes
    case tooLarge
    case unreadable
}

enum PasteboardFallback {
    static func copy(probe: AXProbe) -> Result<String, SelectionCaptureFailure> {
        let pasteboard = NSPasteboard.general
        let preflight = CopyFallbackPolicy.preflight(CopyFallbackPreconditions(
            accessibilityTrusted: probe.trusted,
            frontmostMatchesFocus: probe.frontmostMatchesFocus,
            secureInput: probe.secureInput,
            protectedField: probe.isSecureField,
            selectedRangeLength: probe.selectedRangeLength))
        if let failure = preflight { return .failure(failure) }

        let snapshot: PasteboardSnapshot
        do {
            snapshot = try capture(pasteboard)
        } catch PasteboardSnapshotError.tooLarge, PasteboardSnapshotError.tooManyItems, PasteboardSnapshotError.tooManyTypes {
            return .failure(.clipboardTooLarge)
        } catch {
            return .failure(.clipboardUnreadable)
        }
        let previousText = pasteboard.string(forType: .string)

        // Test-only window widener; normal runs have no delay.
        if let raw = ProcessInfo.processInfo.environment["REBECCAI_PRECHECK_DELAY_MS"],
           let milliseconds = Double(raw), milliseconds > 0 {
            Thread.sleep(forTimeInterval: milliseconds / 1000)
        }

        // Focus, protection and the pasteboard itself must still be the same
        // immediately before we send Cmd+C.
        let beforeCopy = AXSelectionReader.read()
        guard beforeCopy.secureInput == false,
              beforeCopy.isSecureField == false,
              beforeCopy.frontmostPID == probe.frontmostPID,
              beforeCopy.frontmostMatchesFocus,
              sameElement(beforeCopy.focusedElement, probe.focusedElement),
              pasteboard.changeCount == snapshot.changeCount else {
            return .failure(.focusChanged)
        }

        sendCopy()
        var observedChangeCount = snapshot.changeCount
        var copiedText: String?
        var copiedTypes: [String] = []
        let deadline = Date().addingTimeInterval(Double(CopyFallbackPolicy.copyDeadlineMilliseconds) / 1000)
        while Date() < deadline {
            if pasteboard.changeCount != snapshot.changeCount {
                observedChangeCount = pasteboard.changeCount
                copiedText = pasteboard.string(forType: .string)
                copiedTypes = (pasteboard.types ?? []).map(\.rawValue)
                break
            }
            Thread.sleep(forTimeInterval: Double(CopyFallbackPolicy.pollStepMilliseconds) / 1000)
        }

        let evidence = CopyFallbackEvidence(
            changeCountDelta: observedChangeCount - snapshot.changeCount,
            types: copiedTypes,
            copiedText: copiedText,
            previousText: previousText,
            selectedRangeLength: probe.selectedRangeLength)

        switch CopyDecisionPolicy.decide(evidence) {
        case .accept(let text):
            if let raw = ProcessInfo.processInfo.environment["REBECCAI_RESTORE_DELAY_MS"],
               let milliseconds = Double(raw), milliseconds > 0 {
                Thread.sleep(forTimeInterval: milliseconds / 1000)
            }
            guard restore(snapshot, into: pasteboard, expectedChangeCount: observedChangeCount) else {
                // A newer user copy appeared while we were restoring; discard
                // our result and leave that copy untouched.
                return .failure(.copyRace)
            }
            let normalized = SelectionText.normalize(text)
            return normalized.isEmpty ? .failure(.noSelection) : .success(normalized)
        case .refuse(let failure, let shouldRestore):
            if shouldRestore {
                _ = restore(snapshot, into: pasteboard, expectedChangeCount: observedChangeCount)
            }
            return .failure(failure)
        }
    }

    private static func capture(_ pasteboard: NSPasteboard) throws -> PasteboardSnapshot {
        let current = pasteboard.changeCount
        let objects = pasteboard.pasteboardItems ?? []
        guard objects.count <= CopyFallbackPolicy.snapshotItemLimit else { throw PasteboardSnapshotError.tooManyItems }
        var items: [[NSPasteboard.PasteboardType: Data]] = []
        var total = 0
        for object in objects {
            let types = object.types
            guard types.count <= CopyFallbackPolicy.snapshotTypeLimit else { throw PasteboardSnapshotError.tooManyTypes }
            var entry: [NSPasteboard.PasteboardType: Data] = [:]
            for type in types {
                guard let data = object.data(forType: type) else { throw PasteboardSnapshotError.unreadable }
                total += data.count
                guard total <= CopyFallbackPolicy.snapshotByteLimit else { throw PasteboardSnapshotError.tooLarge }
                entry[type] = data
            }
            items.append(entry)
        }
        return PasteboardSnapshot(changeCount: current, items: items, totalBytes: total)
    }

    /// Restores only while the pasteboard still belongs to our copy operation.
    /// Legacy UTF-16 aliases are re-derived from the primary text and are not
    /// written back individually; every other readable type is verified.
    private static func restore(_ snapshot: PasteboardSnapshot,
                                into pasteboard: NSPasteboard,
                                expectedChangeCount: Int) -> Bool {
        guard pasteboard.changeCount == expectedChangeCount else { return false }
        let derivedAliases: Set<String> = [
            "NSStringPboardType", "public.utf16-external-plain-text",
            "CorePasteboardFlavorType 0x75743136",
        ]
        var objects: [NSPasteboardItem] = []
        var expectedTypes: [NSPasteboard.PasteboardType] = []
        for entry in snapshot.items {
            let item = NSPasteboardItem()
            let hasText = entry[.string] != nil
                || entry[NSPasteboard.PasteboardType("public.utf8-plain-text")] != nil
            for (type, data) in entry {
                if hasText && derivedAliases.contains(type.rawValue) { continue }
                guard item.setData(data, forType: type) else { return false }
                expectedTypes.append(type)
            }
            objects.append(item)
        }
        pasteboard.clearContents()
        guard !objects.isEmpty else { return true }
        guard pasteboard.writeObjects(objects) else { return false }
        for type in expectedTypes where pasteboard.data(forType: type) == nil {
            return false
        }
        return true
    }

    private static func sendCopy() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let keyCode = CGKeyCode(kVK_ANSI_C)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private static func sameElement(_ lhs: AXUIElement?, _ rhs: AXUIElement?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (lhs?, rhs?): return CFEqual(lhs, rhs)
        default: return false
        }
    }
}
