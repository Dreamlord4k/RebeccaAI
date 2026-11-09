import Foundation

/// Clipboard payloads for chat presentation. Rendering never writes to the
/// pasteboard; only an explicit copy action uses these values.
enum ChatCopy {
    static func message(_ source: String) -> String { source }
    static func formula(_ latex: String) -> String { latex }
    static func code(_ source: String) -> String { source }
}
