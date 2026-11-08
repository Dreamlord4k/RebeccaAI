import Foundation

public struct HotkeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = HotkeyModifiers(rawValue: 1 << 0)
    public static let option = HotkeyModifiers(rawValue: 1 << 1)
    public static let shift = HotkeyModifiers(rawValue: 1 << 2)
    public static let command = HotkeyModifiers(rawValue: 1 << 3)
    public static let primary: HotkeyModifiers = [.control, .option, .command]

    public var hasPrimary: Bool { !isDisjoint(with: .primary) }

    var canonicalNames: [String] {
        var names: [String] = []
        if contains(.control) { names.append("Control") }
        if contains(.option) { names.append("Option") }
        if contains(.shift) { names.append("Shift") }
        if contains(.command) { names.append("Command") }
        return names
    }

    public var symbols: String {
        var value = ""
        if contains(.control) { value += "⌃" }
        if contains(.option) { value += "⌥" }
        if contains(.shift) { value += "⇧" }
        if contains(.command) { value += "⌘" }
        return value
    }
}

public struct HotkeyKey: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init?(rawValue: String) {
        let normalized = Self.normalize(token: rawValue)
        guard Self.known.contains(normalized) else { return nil }
        self.rawValue = normalized
    }

    private init(known: String) { self.rawValue = known }

    private static let named = [
        "SPACE", "RETURN", "TAB", "ESCAPE", "DELETE", "FORWARD_DELETE",
        "HOME", "END", "PAGE_UP", "PAGE_DOWN", "LEFT", "RIGHT", "UP", "DOWN",
    ]
    private static let punctuation = ["-", "=", "[", "]", ";", "'", ",", ".", "/", "\\", "`"]
    private static let known: Set<String> = {
        var values = Set<String>()
        values.formUnion("ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init))
        values.formUnion("0123456789".map(String.init))
        values.formUnion((1...20).map { "F\($0)" })
        values.formUnion(named)
        values.formUnion(punctuation)
        return values
    }()

    public static func parse(token: String) -> HotkeyKey? {
        HotkeyKey(rawValue: token.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public var displayName: String {
        switch rawValue {
        case "SPACE": return "Space"
        case "RETURN": return "↩"
        case "TAB": return "⇥"
        case "ESCAPE": return "Esc"
        case "DELETE": return "⌫"
        case "FORWARD_DELETE": return "⌦"
        case "HOME": return "Home"
        case "END": return "End"
        case "PAGE_UP": return "PgUp"
        case "PAGE_DOWN": return "PgDn"
        case "LEFT": return "←"
        case "RIGHT": return "→"
        case "UP": return "↑"
        case "DOWN": return "↓"
        default: return rawValue
        }
    }

    private static func normalize(token: String) -> String {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()
        switch upper {
        case "ENTER", "RET": return "RETURN"
        case "ESC": return "ESCAPE"
        case "BACKSPACE", "DEL": return "DELETE"
        case "FORWARD DELETE", "FORWARD-DELETE", "FORWARD_DELETE": return "FORWARD_DELETE"
        case "SPACEBAR": return "SPACE"
        case "PGUP", "PAGEUP": return "PAGE_UP"
        case "PGDN", "PAGEDOWN": return "PAGE_DOWN"
        case "UPARROW": return "UP"
        case "DOWNARROW": return "DOWN"
        case "LEFTARROW": return "LEFT"
        case "RIGHTARROW": return "RIGHT"
        default: return upper.count == 1 ? upper : upper
        }
    }
}

public enum HotkeyShortcutError: Error, Equatable, CustomStringConvertible {
    case empty
    case tooLong
    case malformed
    case missingKey
    case multipleKeys
    case missingPrimaryModifier
    case unsupportedKey(String)

    public var description: String {
        switch self {
        case .empty: return "Укажите комбинацию."
        case .tooLong: return "Комбинация длиннее 100 символов."
        case .malformed: return "Не удалось разобрать комбинацию."
        case .missingKey: return "Добавьте клавишу, например T."
        case .multipleKeys: return "В комбинации должна быть одна клавиша."
        case .missingPrimaryModifier: return "Нужен хотя бы один модификатор ⌘, ⌥ или ⌃."
        case .unsupportedKey(let key): return "Клавиша «\(key)» не поддерживается."
        }
    }
}

public struct HotkeyShortcut: Equatable, Sendable {
    public let key: HotkeyKey
    public let modifiers: HotkeyModifiers

    public init(key: HotkeyKey, modifiers: HotkeyModifiers) {
        self.key = key
        self.modifiers = modifiers
    }

    public var canonical: String {
        (modifiers.canonicalNames + [key.rawValue]).joined(separator: "+")
    }

    public var display: String {
        modifiers.symbols + key.displayName
    }

    public static func parse(_ raw: String) throws -> HotkeyShortcut {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw HotkeyShortcutError.empty }
        guard value.count <= 100 else { throw HotkeyShortcutError.tooLong }

        let expanded = value
            .replacingOccurrences(of: "⌃", with: "+Control+")
            .replacingOccurrences(of: "⌥", with: "+Option+")
            .replacingOccurrences(of: "⇧", with: "+Shift+")
            .replacingOccurrences(of: "⌘", with: "+Command+")
        let tokens = expanded.split(separator: "+", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { throw HotkeyShortcutError.malformed }

        var modifiers = HotkeyModifiers()
        var key: HotkeyKey?
        for token in tokens {
            if let modifier = Self.modifier(named: token) {
                modifiers.insert(modifier)
                continue
            }
            guard key == nil else {
                if HotkeyKey.parse(token: token) != nil { throw HotkeyShortcutError.multipleKeys }
                throw HotkeyShortcutError.unsupportedKey(token)
            }
            guard let parsed = HotkeyKey.parse(token: token) else {
                throw HotkeyShortcutError.unsupportedKey(token)
            }
            key = parsed
        }

        guard let key else { throw HotkeyShortcutError.missingKey }
        guard modifiers.hasPrimary else { throw HotkeyShortcutError.missingPrimaryModifier }
        return HotkeyShortcut(key: key, modifiers: modifiers)
    }

    private static func modifier(named token: String) -> HotkeyModifiers? {
        switch token.lowercased() {
        case "cmd", "command", "meta", "super", "commandorcontrol", "cmdorctrl": return .command
        case "opt", "option", "alt": return .option
        case "ctrl", "control": return .control
        case "shift": return .shift
        default: return nil
        }
    }
}
