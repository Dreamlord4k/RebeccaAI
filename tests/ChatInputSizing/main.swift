import AppKit

let font = NSFont.systemFont(ofSize: 16)
let empty = ChatInputSizing.height(text: "", width: 220, font: font)
let oneLine = ChatInputSizing.height(text: "Короткая строка", width: 220, font: font)
let wrapped = ChatInputSizing.height(text: String(repeating: "длинное сообщение ", count: 12), width: 220, font: font)
let explicit = ChatInputSizing.height(text: "одна\nдве\n", width: 220, font: font)
let capped = ChatInputSizing.height(text: String(repeating: "много текста ", count: 500), width: 220, font: font)
precondition(empty == oneLine && empty >= ChatInputSizing.minimumHeight)
precondition(wrapped > oneLine && explicit > oneLine)
precondition(capped == ChatInputSizing.maximumHeight)
precondition(ChatInputSizing.height(text: String(repeating: "слово ", count: 8), width: 120, font: font) > ChatInputSizing.height(text: String(repeating: "слово ", count: 8), width: 400, font: font))
print("PASS: chat input grows, wraps and caps height")
