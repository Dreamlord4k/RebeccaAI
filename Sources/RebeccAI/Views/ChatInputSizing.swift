import AppKit

enum ChatInputSizing {
    static let minimumHeight: CGFloat = 28
    static let maximumHeight: CGFloat = 128

    static func height(text: String, width: CGFloat, font: NSFont) -> CGFloat {
        let content = text.isEmpty ? " " : text + (text.hasSuffix("\n") ? " " : "")
        let storage = NSTextStorage(string: content, attributes: [.font: font])
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: max(1, width - 8), height: .greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        let measured = ceil(layout.usedRect(for: container).height + 8)
        return min(max(measured, minimumHeight), maximumHeight)
    }
}
