import AppKit
import Carbon.HIToolbox

struct PasteboardSnapshot {
    let changeCount: Int
    let items: [[NSPasteboard.PasteboardType: Data]]
    let totalBytes: Int
}

enum PasteboardSnapshotError: Error, CustomStringConvertible {
    case tooManyItems(Int)
    case tooManyTypes(String, Int)
    case tooLarge(Int)
    case unreadable(String)

    var description: String {
        switch self {
        case .tooManyItems(let count): return "слишком много элементов буфера (\(count))"
        case .tooManyTypes(let type, let count): return "слишком много типов в \(type) (\(count))"
        case .tooLarge(let bytes): return "буфер больше \(bytes) байт"
        case .unreadable(let type): return "тип \(type) не читается целиком"
        }
    }
}

/// All-or-nothing pasteboard snapshot. Unsupported/lazy content aborts the copy
/// fallback before Cmd+C is sent, so the old clipboard is never partially kept.
enum PasteboardUtility {
    static let byteLimit = 8 * 1024 * 1024
    static let itemLimit = 64
    static let typeLimit = 256

    static func capture(_ pasteboard: NSPasteboard) throws -> PasteboardSnapshot {
        let current = pasteboard.changeCount
        let objects = pasteboard.pasteboardItems ?? []
        guard objects.count <= itemLimit else { throw PasteboardSnapshotError.tooManyItems(objects.count) }

        var items: [[NSPasteboard.PasteboardType: Data]] = []
        var total = 0
        for object in objects {
            let types = object.types
            guard types.count <= typeLimit else {
                throw PasteboardSnapshotError.tooManyTypes(object.types.first?.rawValue ?? "?", types.count)
            }
            var entry: [NSPasteboard.PasteboardType: Data] = [:]
            for type in types {
                guard let data = object.data(forType: type) else {
                    throw PasteboardSnapshotError.unreadable(type.rawValue)
                }
                total += data.count
                guard total <= byteLimit else { throw PasteboardSnapshotError.tooLarge(total) }
                entry[type] = data
            }
            items.append(entry)
        }
        return PasteboardSnapshot(changeCount: current, items: items, totalBytes: total)
    }

    static func text(_ pasteboard: NSPasteboard) -> String? {
        pasteboard.string(forType: .string)
    }

    /// A Cmd+C can copy a file, image or promise instead of a text selection.
    /// Those types are not evidence of selected text and must never reach the
    /// translator (Finder returned a file name as plain text in the prototype).
    static func forbiddenType(in pasteboard: NSPasteboard) -> String? {
        let forbidden: Set<String> = [
            "public.file-url", "NSFilenamesPboardType", "com.apple.finder.node",
            "com.apple.pasteboard.promised-file-url", "com.apple.NSFilePromiseItemMetaData",
            "public.tiff", "public.png", "public.jpeg", "public.heic", "public.pdf",
            "com.apple.webarchive"
        ]
        for type in pasteboard.types ?? [] where forbidden.contains(type.rawValue) {
            return type.rawValue
        }
        return nil
    }

    /// Restores only while the pasteboard still belongs to our copy operation.
    /// Any later write increments changeCount and makes restoration a no-op.
    @discardableResult
    static func restore(_ snapshot: PasteboardSnapshot,
                        into pasteboard: NSPasteboard,
                        expectedChangeCount: Int) -> Bool {
        guard pasteboard.changeCount == expectedChangeCount else { return false }

        // Some legacy text flavours are aliases of the same string and cannot be
        // written back individually. They are skipped only when the primary text
        // representation is present; every other type is restored or the whole
        // restore fails before touching the pasteboard.
        let derivedTextAliases: Set<String> = [
            "NSStringPboardType", "public.utf16-external-plain-text",
            "CorePasteboardFlavorType 0x75743136"
        ]
        var objects: [NSPasteboardItem] = []
        var expectedTypes: [NSPasteboard.PasteboardType] = []
        for entry in snapshot.items {
            let item = NSPasteboardItem()
            let hasText = entry[.string] != nil
                || entry[NSPasteboard.PasteboardType("public.utf8-plain-text")] != nil
            for (type, data) in entry {
                if hasText && derivedTextAliases.contains(type.rawValue) { continue }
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
}

enum SecureInput {
    static var isEnabled: Bool { IsSecureEventInputEnabled() }
}
