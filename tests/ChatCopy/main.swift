import Foundation

let mixed = "# Итог\n\nТекст **жирный**, диакритика: й ё Ж.\n\n`let код = \"Привет\"`\n\nФормула: $E = mc^2$ и\n\n$$\n\\int_0^1 x^2\\,dx = \\frac{1}{3}\n$$\n"
precondition(ChatCopy.message(mixed) == mixed,
             "whole-message copy must preserve Markdown, Unicode, code and formulas exactly")
precondition(ChatCopy.formula("\\frac{1}{3}") == "\\frac{1}{3}")
precondition(ChatCopy.code("let код = \"Привет\"\n") == "let код = \"Привет\"\n")
precondition(ChatCopy.message("") == "")

print("PASS: chat copy payloads preserve Markdown, formulas, code and Unicode")
