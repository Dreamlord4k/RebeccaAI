import Foundation
import RebeccAICore

private func decodeHotkey(_ json: String) -> HotkeySettings? {
    (try? JSONDecoder().decode(HotkeySettings.self, from: Data(json.utf8)))
}

func hotkeyChecks() -> [(String, Bool)] {
    let defaultShortcut = try? HotkeyShortcut.parse(HotkeySettings.defaultClipboard)
    let parsed = try? HotkeyShortcut.parse("Option+Command+T")
    let symbols = try? HotkeyShortcut.parse("⌥⌘T")
    let reversed = try? HotkeyShortcut.parse("command+option+t")
    let legacy = try? HotkeyShortcut.parse("CommandOrControl+Shift+Space")
    let controlF1 = try? HotkeyShortcut.parse("Control+F1")
    let punctuation = try? HotkeyShortcut.parse("CommandOrControl+=")
    let canonical = "Option+Command+T"

    var invalid = Settings()
    invalid.hotkeys.clipboard = ""
    var disabled = Settings()
    disabled.hotkeys.enabled = false
    disabled.hotkeys.clipboard = ""

    var symbolInput = Settings()
    symbolInput.hotkeys.clipboard = "⌥⌘T"
    let normalized = symbolInput.normalized()

    let legacyDefault = decodeHotkey(#"{"clipboard":"CommandOrControl+Shift+Space"}"#)
    let legacyCustom = decodeHotkey(#"{"clipboard":"Ctrl+Shift+K"}"#)
    let savedDisabled = decodeHotkey(#"{"clipboard":"Option+Command+T","enabled":false}"#)

    var roundTrip = Settings()
    roundTrip.hotkeys.enabled = false
    roundTrip.hotkeys.clipboard = "Control+F2"
    let savedRoundTrip = (try? JSONEncoder().encode(roundTrip))
        .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }

    func rejects(_ raw: String) -> Bool { (try? HotkeyShortcut.parse(raw)) == nil }

    return [
        ("default hotkey parses and displays", defaultShortcut?.canonical == canonical && defaultShortcut?.display == "⌥⌘T"),
        ("hotkey words and symbols are equivalent",
         parsed == symbols && parsed == reversed && parsed?.modifiers == [.option, .command] && parsed?.key.rawValue == "T"),
        ("legacy placeholder still parses", legacy?.display == "⇧⌘Space"),
        ("hotkey requires one key and a primary modifier",
         rejects("T") && rejects("Shift+F1") && rejects("Command+T+U") && rejects("Hyper+T") && rejects("") && rejects("Command+Unsupported")),
        ("function and punctuation keys parse", controlF1?.display == "⌃F1" && punctuation?.key.rawValue == "="),
        ("settings canonicalize the hotkey", normalized.hotkeys.clipboard == canonical && normalized.validationErrors().isEmpty),
        ("empty hotkey is invalid while enabled", invalid.validationErrors().contains("hotkeys.clipboard")),
        ("disabled hotkey may be empty", disabled.validationErrors().isEmpty),
        ("legacy hotkey placeholder migrates once", legacyDefault?.clipboard == canonical && legacyDefault?.enabled == true),
        ("legacy custom hotkey is preserved", legacyCustom?.clipboard == "Ctrl+Shift+K" && legacyCustom?.enabled == true),
        ("saved disabled state survives decoding", savedDisabled?.enabled == false),
        ("hotkey settings round trip", savedRoundTrip?.hotkeys == roundTrip.hotkeys),
    ]
}
