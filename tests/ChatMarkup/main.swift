import Foundation

let source = "Привет **мир**\n\n- один\n- два\n\n| Имя | CPU |\n| --- | --- |\n| Режим | 34% |\n\n```swift\nlet x = 1\n```\n\n$$\n\\frac{1}{2}\n$$"
let blocks = ChatMarkup.blocks(source)
precondition(blocks == [.text("Привет **мир**"), .list(["• один", "• два"]), .table([["Имя", "CPU"], ["Режим", "34%"]]), .code(language: "swift", source: "let x = 1\n"), .math("\\frac{1}{2}", raw: "$$\n\\frac{1}{2}\n$$")])
precondition(ChatMarkup.blocks("```swift\nlet x = 1") == [.text("```swift\nlet x = 1")])
precondition(ChatMarkup.blocks("~~~python\nprint(1)\n~~~") == [.code(language: "python", source: "print(1)\n")])
precondition(ChatMarkup.blocks("$$\n\\frac{1}{") == [.text("$$\n\\frac{1}{")])
let parts = ChatMarkup.inlineMath("Русский $x^2$ и `$не формула` и $незакрыто")
precondition(parts.filter { $0.1 && $0.3 }.count == 1 && parts.first(where: { $0.1 && $0.3 })?.0 == "x^2")
precondition(parts.last?.2 == "$незакрыто" && parts.last?.3 == false)
let unsafe = "<script>alert(1)</script> ![x](https://example.com/pixel.png)"
precondition(ChatMarkup.blocks(unsafe) == [.text(unsafe)])
precondition(ChatMarkup.blocks("| A | B |\n| --- | --- |\n| a\\|b | `x|y` |") == [.table([["A", "B"], ["a\\|b", "`x|y`"]])])
precondition(ChatMarkup.blocks("- first\n  - nested\n1. ordered") == [.list(["• first", "  • nested", "1. ordered"])])
precondition(ChatMarkup.blocks("## Заголовок\nтекст") == [.heading(level: 2, text: "Заголовок"), .text("текст")])
precondition(ChatMarkup.blocks("\\[\n\\frac{1}{2}\n\\]") == [.math("\\frac{1}{2}", raw: "\\[\n\\frac{1}{2}\n\\]")])
let slashMath = ChatMarkup.inlineMath("Тест \\(x^2\\) и `\\(код\\)`")
precondition(slashMath.filter { $0.1 }.count == 1 && slashMath.first(where: { $0.1 })?.2 == "\\(x^2\\)")
precondition(!ChatMarkup.isSafeFormula(String(repeating: "{", count: 33)))
precondition(!ChatMarkup.isSafeFormula(String(repeating: "x", count: 1025)))
print("PASS: chat blocks, streaming fallbacks and literal untrusted markup")
