import AppKit
import SwiftUI
import RebeccAICore

@main
struct TextEditingChecks {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        let menu = ApplicationMenu.make()
        guard let edit = menu.items.first(where: { $0.submenu?.title == "Правка" })?.submenu else {
            fatalError("Edit menu is missing")
        }
        let items = edit.items.filter { !$0.isSeparatorItem }
        let expected = ["Отменить": "z", "Повторить": "Z", "Вырезать": "x", "Копировать": "c", "Вставить": "v", "Выделить все": "a"]
        precondition(items.count == expected.count)
        for item in items {
            guard let key = expected[item.title] else { fatalError("unexpected edit item \(item.title)") }
            precondition(item.keyEquivalent == key)
            precondition(item.keyEquivalentModifierMask.contains(.command))
        }

        let view = InputTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 60))
        view.allowsUndo = true
        var submitted = 0
        var escaped = 0
        view.submit = { submitted += 1 }
        view.escape = { escaped += 1 }

        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ characters: String = "\r") -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                             windowNumber: 0, context: nil, characters: characters,
                             charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        }

        view.keyDown(with: key(36))
        view.keyDown(with: key(76))
        precondition(submitted == 2)
        view.string = ""
        view.keyDown(with: key(36, [.shift]))
        view.keyDown(with: key(76, [.shift]))
        precondition(view.string == "\n\n")
        view.keyDown(with: key(53, [], "\u{1b}"))
        precondition(escaped == 1)

        // Pasteboard is a Mach service (com.apple.pasteboard.1). Some sandboxed
        // runners deny it; the menu/keyboard checks above still work, but a
        // clipboard PASS would be false. Report a clear skip instead.
        let pasteboard = NSPasteboard.general
        let probe = "rebeccai-pasteboard-\(UUID().uuidString)"
        pasteboard.clearContents()
        let wroteProbe = pasteboard.setString(probe, forType: .string)
        guard wroteProbe, pasteboard.string(forType: .string) == probe else {
            print("SKIP: NSPasteboard unavailable in this sandboxed environment; clipboard and attachment paste checks were not run (menu and key editing passed).")
            return
        }

        NSPasteboard.general.clearContents()
        view.string = "копировать меня"
        view.selectAll(nil)
        precondition(view.performKeyEquivalent(with: key(8, [.command], "c")))
        precondition(NSPasteboard.general.string(forType: .string) == "копировать меня")

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("строка 1\nстрока 2", forType: .string)
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        precondition(view.performKeyEquivalent(with: key(9, [.command], "v")))
        precondition(view.string == "копировать менястрока 1\nстрока 2")

        view.selectAll(nil)
        precondition(view.performKeyEquivalent(with: key(0, [.command], "a")))
        precondition(view.selectedRange() == NSRange(location: 0, length: (view.string as NSString).length))

        let beforeCut = view.string
        view.setSelectedRange(NSRange(location: 0, length: 1))
        precondition(view.performKeyEquivalent(with: key(7, [.command], "x")))
        precondition(view.string == String(beforeCut.dropFirst()))

        var files: [URL] = []
        var images: [String] = []
        view.onFiles = { files = $0 }
        view.onImageData = { _, name in images.append(name) }
        let attachmentURL = FileManager.default.temporaryDirectory.appendingPathComponent("rebeccai-paste-check.txt")
        try? "вложение".write(to: attachmentURL, atomically: true, encoding: .utf8)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([attachmentURL as NSURL])
        let beforeFiles = view.string
        view.paste(nil)
        precondition(files.map(\.path) == [attachmentURL.path] && view.string == beforeFiles)
        NSPasteboard.general.clearContents()
        let pixel = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2n0sAAAAASUVORK5CYII=")!
        NSPasteboard.general.setData(pixel, forType: .png)
        view.paste(nil)
        precondition(images == ["Вставленное изображение.png"] && view.string == beforeFiles)
        try? FileManager.default.removeItem(at: attachmentURL)
        print("PASS: standard AppKit menu and input editing actions")
    }
}
