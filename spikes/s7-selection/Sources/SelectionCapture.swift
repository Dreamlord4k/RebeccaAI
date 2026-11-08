import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct CaptureReport {
    enum Source: String {
        case accessibility = "AX"
        case clipboard = "COPY"
        case refused = "REFUSED"
    }

    let source: Source
    let text: String?
    let summary: String
    let detail: String
    let appName: String
    let bundleID: String
    let durationMS: Int
    let trusted: Bool
    let secureInput: Bool
    let restored: Bool?
    let copyTypes: [String]

    var characterCount: Int { text?.count ?? 0 }
}

final class SelectionCapture {
    static let copyDeadlineMilliseconds = 300
    static let pollStepMilliseconds = 10

    func capture() -> CaptureReport {
        let started = Date()
        let pasteboard = NSPasteboard.general
        let ax = AXReader.snapshot()
        var copyTypes: [String] = []

        func report(_ source: CaptureReport.Source,
                    text: String?,
                    summary: String,
                    detail: String,
                    restored: Bool? = nil) -> CaptureReport {
            CaptureReport(source: source,
                          text: text,
                          summary: summary,
                          detail: detail,
                          appName: ax.frontmostName,
                          bundleID: ax.frontmostBundleID,
                          durationMS: Int(Date().timeIntervalSince(started) * 1000),
                          trusted: ax.trusted,
                          secureInput: ax.secureInput,
                          restored: restored,
                          copyTypes: copyTypes)
        }

        if ax.frontmostPID == getpid() {
            return report(.refused, text: nil,
                          summary: "Фокус в служебном окне",
                          detail: "Выделение читается только у другого приложения.")
        }
        if !ax.trusted {
            return report(.refused, text: nil,
                          summary: "Нужен Accessibility",
                          detail: "Без разрешения нельзя проверить фокус и защищённое поле; copy-fallback отключён.")
        }
        if ax.secureInput {
            return report(.refused, text: nil,
                          summary: "Secure Input включён",
                          detail: "Копирование через Cmd+C запрещено, пока ввод защищён.")
        }
        if ax.isSecureField {
            return report(.refused, text: nil,
                          summary: "Защищённое поле",
                          detail: "Содержимое защищённого поля не читается и не копируется.")
        }
        if let text = ax.selectedText, !text.isEmpty,
           ProcessInfo.processInfo.environment["S7_SPIKE_FORCE_COPY"] != "1" {
            guard ax.frontmostMatchesFocus else {
                return report(.refused, text: nil,
                              summary: "Фокус не подтверждён",
                              detail: "Focused element не принадлежит активному приложению.")
            }
            let safeText = normalize(text)
            return report(.accessibility, text: safeText,
                          summary: "Выделение прочитано через Accessibility",
                          detail: "\(ax.role ?? "?") / \(ax.subrole ?? "-"), \(safeText.count) символов")
        }

        // AX has no selected text: allow one bounded copy attempt only when the
        // focused element belongs to the frontmost app, no protection is on and
        // AX exposes a non-empty range that can verify the copied length.
        guard ax.frontmostMatchesFocus else {
            return report(.refused, text: nil,
                          summary: "AX не дал текст, фокус не подтверждён",
                          detail: "Copy-fallback без проверенного focused element запрещён.")
        }
        guard ax.selectedRangeLength > 0 else {
            return report(.refused, text: nil,
                          summary: "AX не подтвердил выделение",
                          detail: "Нет selected range; Cmd+C не отправлялся, буфер не тронут.")
        }

        let snapshot: PasteboardSnapshot
        do {
            snapshot = try PasteboardUtility.capture(pasteboard)
        } catch {
            return report(.refused, text: nil,
                          summary: "Буфер нельзя сохранить",
                          detail: "Copy-fallback отменён до Cmd+C: \(error).")
        }
        let previousText = PasteboardUtility.text(pasteboard)

        // Re-verify everything immediately before sending Cmd+C.
        if let rawDelay = ProcessInfo.processInfo.environment["S7_SPIKE_PRECHECK_DELAY_MS"],
           let milliseconds = Double(rawDelay), milliseconds > 0 {
            Thread.sleep(forTimeInterval: milliseconds / 1000)
        }
        let beforeCopy = AXReader.snapshot()
        guard beforeCopy.secureInput == false,
              beforeCopy.isSecureField == false,
              beforeCopy.frontmostPID == ax.frontmostPID,
              beforeCopy.frontmostMatchesFocus,
              sameElement(beforeCopy.focusedElement, ax.focusedElement),
              pasteboard.changeCount == snapshot.changeCount else {
            return report(.refused, text: nil,
                          summary: "Состояние изменилось до копирования",
                          detail: "Фокус, защита или буфер уже не те; Cmd+C не отправлен.")
        }

        sendCopy()

        var observedChangeCount = snapshot.changeCount
        var copiedText: String?
        let deadline = Date().addingTimeInterval(Double(Self.copyDeadlineMilliseconds) / 1000)
        while Date() < deadline {
            if pasteboard.changeCount != snapshot.changeCount {
                observedChangeCount = pasteboard.changeCount
                copiedText = PasteboardUtility.text(pasteboard)
                copyTypes = (pasteboard.types ?? []).map(\.rawValue).sorted()
                break
            }
            Thread.sleep(forTimeInterval: Double(Self.pollStepMilliseconds) / 1000)
        }

        guard observedChangeCount != snapshot.changeCount else {
            return report(.refused, text: nil,
                          summary: "Копирование не сработало",
                          detail: "Буфер не изменился за \(Self.copyDeadlineMilliseconds) мс; старый текст не переведён.")
        }

        // More than one write during our attempt = someone else also copied.
        guard observedChangeCount == snapshot.changeCount + 1 else {
            return report(.refused, text: nil,
                          summary: "Гонка буфера",
                          detail: "За операцию было несколько записей; буфер не восстанавливался.")
        }

        let afterCopy = AXReader.snapshot()
        let focusStable = afterCopy.frontmostPID == ax.frontmostPID &&
            afterCopy.frontmostMatchesFocus &&
            sameElement(afterCopy.focusedElement, ax.focusedElement) &&
            afterCopy.secureInput == false && afterCopy.isSecureField == false

        // A foreign copy is never restored: if the content cannot be tied to the
        // AX-confirmed range, the user's newer clipboard must win.
        guard let rawText = copiedText, !rawText.isEmpty else {
            let restored = PasteboardUtility.restore(snapshot, into: pasteboard,
                                                     expectedChangeCount: observedChangeCount)
            return report(.refused, text: nil,
                          summary: "Нет текста в новом буфере",
                          detail: restored ? "Буфер восстановлен." : "Буфер уже изменил пользователь; не перезаписан.",
                          restored: restored)
        }

        if let forbidden = PasteboardUtility.forbiddenType(in: pasteboard) {
            let restored = PasteboardUtility.restore(snapshot, into: pasteboard,
                                                     expectedChangeCount: observedChangeCount)
            return report(.refused, text: nil,
                          summary: "Скопирован не текст",
                          detail: "Тип \(forbidden) означает файл/картинку, не выделение. "
                              + (restored ? "Буфер восстановлен." : "Буфер не перезаписан."),
                          restored: restored)
        }

        if rawText.utf16.count != ax.selectedRangeLength {
            let restored = PasteboardUtility.restore(snapshot, into: pasteboard,
                                                     expectedChangeCount: observedChangeCount)
            return report(.refused, text: nil,
                          summary: "Длина не совпала с выделением",
                          detail: "AX range \(ax.selectedRangeLength), копия \(rawText.utf16.count); "
                              + (restored ? "буфер восстановлен." : "буфер не перезаписан."),
                          restored: restored)
        }

        guard previousText == nil || rawText != previousText else {
            let restored = PasteboardUtility.restore(snapshot, into: pasteboard,
                                                     expectedChangeCount: observedChangeCount)
            return report(.refused, text: nil,
                          summary: "Текст совпал со старым буфером",
                          detail: restored ? "Происхождение не доказано; буфер восстановлен." : "Происхождение не доказано; буфер не перезаписан.",
                          restored: restored)
        }

        let safeText = normalize(rawText)
        if let rawDelay = ProcessInfo.processInfo.environment["S7_SPIKE_RESTORE_DELAY_MS"],
           let milliseconds = Double(rawDelay), milliseconds > 0 {
            Thread.sleep(forTimeInterval: milliseconds / 1000)
        }
        let restored = PasteboardUtility.restore(snapshot, into: pasteboard,
                                                 expectedChangeCount: observedChangeCount)
        guard restored else {
            return report(.refused, text: nil,
                          summary: "Пользователь скопировал новое",
                          detail: "Результат отброшен, чтобы не выдать чужой буфер за выделение.",
                          restored: false)
        }
        return report(.clipboard, text: safeText,
                      summary: "Выделение получено через Cmd+C",
                      detail: "Копия \(safeText.count) символов, буфер восстановлен."
                          + (focusStable ? "" : " Фокус сменился после копирования."),
                      restored: true)
    }

    // MARK: - Helpers

    private func sendCopy() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let keyCode = CGKeyCode(kVK_ANSI_C)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private func sameElement(_ lhs: AXUIElement?, _ rhs: AXUIElement?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (lhs?, rhs?): return CFEqual(lhs, rhs)
        default: return false
        }
    }

    private func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
