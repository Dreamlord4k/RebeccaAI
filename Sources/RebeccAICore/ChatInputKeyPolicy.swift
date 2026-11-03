import Foundation

public enum ChatInputKeyAction: Sendable, Equatable {
    case submit, newline, escape, passThrough
}

public enum ChatInputKeyPolicy {
    /// Enter and keypad Enter submit; Shift adds a newline; IME composition is never interrupted.
    public static func action(keyCode: UInt16, shift: Bool, command: Bool, option: Bool,
                              control: Bool, hasMarkedText: Bool) -> ChatInputKeyAction {
        guard !hasMarkedText else { return .passThrough }
        if keyCode == 36 || keyCode == 76 {
            if shift { return .newline }
            if command || option || control { return .passThrough }
            return .submit
        }
        if keyCode == 53 { return .escape }
        return .passThrough
    }
}
