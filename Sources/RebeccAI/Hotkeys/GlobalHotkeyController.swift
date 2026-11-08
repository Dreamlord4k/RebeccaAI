import AppKit
import Carbon.HIToolbox
import RebeccAICore

private let hotkeySignature: OSType = 0x5337484B // 'S7HK'
private let hotkeyPrimaryID: UInt32 = 1
private let hotkeyProbeID: UInt32 = 2

@MainActor
final class GlobalHotkeyController {
    enum State: Equatable {
        case disabled
        case registered
        case failed(String)
    }

    var onTrigger: (() -> Void)?
    var onStatusChange: ((String) -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var current: HotkeyShortcut?
    private var state: State = .disabled
    private var triggerCount = 0

    init() {
        installHandler()
    }

    var statusText: String {
        switch state {
        case .disabled:
            return "Отключена"
        case .registered:
            guard let current else { return "Не зарегистрирована" }
            let suffix = triggerCount > 0 ? " · нажатий: \(triggerCount)" : ""
            return "Активна: \(current.display)\(suffix)"
        case .failed(let message):
            return "Ошибка: \(message)"
        }
    }

    /// Applies the saved settings: the old registration is removed and the new
    /// one is installed. No selection is read here; only the key is registered.
    @discardableResult
    func apply(_ settings: HotkeySettings) -> String {
        unregister()
        triggerCount = 0
        guard settings.enabled else {
            state = .disabled
            notifyStatus()
            return statusText
        }
        do {
            let shortcut = try HotkeyShortcut.parse(settings.clipboard)
            guard let keyCode = CarbonKeyMap.keyCode(for: shortcut.key) else {
                throw HotkeyShortcutError.unsupportedKey(shortcut.key.rawValue)
            }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(keyCode, shortcut.modifiers.carbonFlags,
                                             EventHotKeyID(signature: hotkeySignature, id: hotkeyPrimaryID),
                                             GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else {
                state = .failed(Self.message(for: status))
                notifyStatus()
                return statusText
            }
            hotKeyRef = ref
            current = shortcut
            state = .registered
        } catch {
            state = .failed(String(describing: error))
        }
        notifyStatus()
        return statusText
    }

    /// Checks availability without changing the active hotkey. Used before a
    /// settings save so a conflicting combination is rejected instead of
    /// silently replacing a working one.
    func validate(_ settings: HotkeySettings) -> String? {
        guard settings.enabled else { return nil }
        do {
            let shortcut = try HotkeyShortcut.parse(settings.clipboard)
            guard let keyCode = CarbonKeyMap.keyCode(for: shortcut.key) else {
                return HotkeyShortcutError.unsupportedKey(shortcut.key.rawValue).description
            }
            if state == .registered, current == shortcut { return nil }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(keyCode, shortcut.modifiers.carbonFlags,
                                             EventHotKeyID(signature: hotkeySignature, id: hotkeyProbeID),
                                             GetApplicationEventTarget(), 0, &ref)
            if let ref { UnregisterEventHotKey(ref) }
            guard status == noErr else { return Self.message(for: status) }
            return nil
        } catch {
            return String(describing: error)
        }
    }

    func stop() {
        unregister()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        state = .disabled
    }

    // MARK: - Registration

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil
        current = nil
    }

    private func installHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr,
                  hotKeyID.signature == hotkeySignature,
                  hotKeyID.id == hotkeyPrimaryID else {
                return OSStatus(eventNotHandledErr)
            }
            let controller = Unmanaged<GlobalHotkeyController>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { controller.handleTrigger() }
            }
            return noErr
        }, 1, &eventType, userData, &handlerRef)
        if status != noErr {
            state = .failed("Не удалось установить обработчик (код \(status)).")
        }
    }

    private func handleTrigger() {
        guard state == .registered else { return }
        triggerCount += 1
        onTrigger?()
        notifyStatus()
    }

    private func notifyStatus() {
        NSLog("RebeccAI hotkey: %@", statusText)
        onStatusChange?(statusText)
    }

    private static func message(for status: OSStatus) -> String {
        switch status {
        case OSStatus(-9878): return "Комбинация уже занята другим приложением."
        case OSStatus(-9879), OSStatus(-50): return "Система отклонила комбинацию."
        default: return "Не удалось зарегистрировать комбинацию (код \(status))."
        }
    }
}
