import AppKit
import Carbon.HIToolbox

final class SpikeAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let capture = SelectionCapture()
    private let panel = SpikePanel()
    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var capturing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "S7"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        let status = registerHotKey()
        SpikeLog.line("S7 spike: hotkey ⌥⌘T registration status=\(status)")
        SpikeLog.line("S7 spike: accessibility trusted=\(AXReader.isTrusted())")
        SpikeLog.line("S7 spike: grant Accessibility to this app in System Settings > Privacy & Security.")
        if status != noErr {
            SpikeLog.line("S7 spike: registration failed; use the status menu item instead.")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
    }

    @objc private func captureNow() {
        captureSelection()
    }

    @objc private func requestAccessibility() {
        _ = AXReader.isTrusted(prompt: true)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func captureSelection() {
        guard !capturing else { return }
        capturing = true
        defer { capturing = false }
        panel.hide()
        let report = capture.capture()
        let hash = report.text.map(SpikeLog.hash) ?? "-"
        SpikeLog.line("S7 spike: source=\(report.source.rawValue) chars=\(report.characterCount) " +
                      "sha256=\(hash) app=\(report.bundleID) trusted=\(report.trusted) " +
                      "secure=\(report.secureInput) ms=\(report.durationMS) " +
                      "restored=\(report.restored.map(String.init) ?? "-") " +
                      "types=\(report.copyTypes.joined(separator: ",")) " +
                      "summary=\"\(report.summary)\" detail=\"\(report.detail)\"")
        panel.show(report)
    }

    // MARK: - Status menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let check = NSMenuItem(title: "Проверить выделение (⌥⌘T)",
                               action: #selector(captureNow), keyEquivalent: "")
        check.target = self
        menu.addItem(check)
        menu.addItem(.separator())

        let trusted = AXReader.isTrusted()
        let access = NSMenuItem(title: "Accessibility: \(trusted ? "разрешено" : "нет")",
                                action: nil, keyEquivalent: "")
        access.isEnabled = false
        menu.addItem(access)
        if !trusted {
            let request = NSMenuItem(title: "Запросить Accessibility…",
                                     action: #selector(requestAccessibility), keyEquivalent: "")
            request.target = self
            menu.addItem(request)
        }
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Выход", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Carbon hotkey

    private func registerHotKey() -> OSStatus {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<SpikeAppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { delegate.captureSelection() }
            return noErr
        }, 1, &eventType, userData, &hotKeyHandler)
        guard installStatus == noErr else { return installStatus }

        let hotKeyID = EventHotKeyID(signature: OSType(0x53375043), id: 1)
        return RegisterEventHotKey(UInt32(kVK_ANSI_T),
                                   UInt32(cmdKey | optionKey),
                                   hotKeyID,
                                   GetApplicationEventTarget(),
                                   0,
                                   &hotKeyRef)
    }
}

@main
struct SelectionSpikeApp {
    static func main() {
        setvbuf(stdout, nil, _IONBF, 0)
        let application = NSApplication.shared
        let delegate = SpikeAppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
