import Foundation

enum ChatBlock: Equatable {
    case text(String)
    case heading(level: Int, text: String)
    case list([String])
    case table([[String]])
    case code(language: String, source: String)
    case math(String, raw: String)
}

enum ChatMarkup {
    static func isSafeFormula(_ source: String) -> Bool {
        guard !source.isEmpty, source.utf8.count <= 1024 else { return false }
        var depth = 0
        for character in source {
            if character == "{" { depth += 1; if depth > 32 { return false } }
            if character == "}" { depth = max(0, depth - 1) }
        }
        return true
    }

    static func blocks(_ source: String) -> [ChatBlock] {
        let lines = source.components(separatedBy: "\n")
        var result: [ChatBlock] = []
        var paragraph: [String] = []
        var i = 0
        func flush() {
            if !paragraph.isEmpty { result.append(.text(paragraph.joined(separator: "\n"))); paragraph = [] }
        }
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let fence = openingFence(trimmed) {
                flush()
                let start = i
                let language = String(trimmed.dropFirst(fence.count)).trimmingCharacters(in: .whitespaces)
                i += 1
                var code: [String] = []
                while i < lines.count && !isClosingFence(lines[i], fence: fence) {
                    code.append(lines[i]); i += 1
                }
                if i < lines.count {
                    let contents = code.joined(separator: "\n") + (code.isEmpty ? "" : "\n")
                    result.append(.code(language: language, source: contents))
                    i += 1
                } else {
                    result.append(.text(lines[start...].joined(separator: "\n")))
                }
            } else if trimmed == "$$" || trimmed == "\\[" || (trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$") && trimmed.count > 4) || (trimmed.hasPrefix("\\[") && trimmed.hasSuffix("\\]") && trimmed.count > 4) {
                flush()
                if trimmed != "$$" && trimmed != "\\[" {
                    result.append(.math(String(trimmed.dropFirst(2).dropLast(2)), raw: line)); i += 1
                } else {
                    let closing = trimmed == "$$" ? "$$" : "\\]"
                    let start = i; i += 1
                    var math: [String] = []
                    while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces) != closing {
                        math.append(lines[i]); i += 1
                    }
                    if i < lines.count {
                        result.append(.math(math.joined(separator: "\n"), raw: lines[start...i].joined(separator: "\n"))); i += 1
                    }
                    else { result.append(.text(lines[start...].joined(separator: "\n"))) }
                }
            } else if let heading = heading(trimmed) {
                flush(); result.append(heading); i += 1
            } else if i + 1 < lines.count, line.contains("|"), isTableDivider(lines[i + 1]) {
                flush()
                var rows = [cells(line)]
                i += 2
                while i < lines.count && lines[i].contains("|") && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(cells(lines[i])); i += 1
                }
                result.append(.table(rows))
            } else if listItem(line) != nil {
                flush()
                var items: [String] = []
                while i < lines.count, let item = listItem(lines[i]) { items.append(item); i += 1 }
                result.append(.list(items))
            } else if trimmed.isEmpty {
                flush(); i += 1
            } else {
                paragraph.append(line); i += 1
            }
        }
        flush()
        return result
    }

    private static func openingFence(_ line: String) -> String? {
        guard let first = line.first, first == "`" || first == "~" else { return nil }
        let run = line.prefix { $0 == first }
        return run.count >= 3 ? String(run) : nil
    }

    private static func isClosingFence(_ line: String, fence: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let marker = fence.first else { return false }
        let run = trimmed.prefix { $0 == marker }
        return run.count >= fence.count && trimmed.dropFirst(run.count).isEmpty
    }

    private static func heading(_ line: String) -> ChatBlock? {
        let level = line.prefix { $0 == "#" }.count
        guard (1...6).contains(level), line.dropFirst(level).hasPrefix(" ") else { return nil }
        return .heading(level: level, text: String(line.dropFirst(level + 1)))
    }

    private static func listItem(_ line: String) -> String? {
        let s = line.trimmingCharacters(in: .whitespaces)
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        if s.hasPrefix("- ") || s.hasPrefix("* ") || s.hasPrefix("+ ") { return indent + "• " + s.dropFirst(2) }
        if let dot = s.firstIndex(of: "."), dot != s.startIndex,
           s[..<dot].allSatisfy(\.isNumber), s[s.index(after: dot)...].hasPrefix(" ") { return indent + s }
        return nil
    }

    private static func cells(_ line: String) -> [String] {
        let text = line.trimmingCharacters(in: .whitespaces)
        var result: [String] = [], cell = ""
        var escaped = false, inCode = false
        for character in text {
            if escaped { cell.append(character); escaped = false; continue }
            if character == "\\" { cell.append(character); escaped = true; continue }
            if character == "`" { inCode.toggle(); cell.append(character); continue }
            if character == "|" && !inCode { result.append(cell); cell = "" }
            else { cell.append(character) }
        }
        result.append(cell)
        if text.hasPrefix("|") && !result.isEmpty { result.removeFirst() }
        if text.hasSuffix("|") && !text.hasSuffix("\\|") && !result.isEmpty { result.removeLast() }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableDivider(_ line: String) -> Bool {
        let parts = cells(line)
        return !parts.isEmpty && parts.allSatisfy { part in
            let value = part.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return value.count >= 3 && value.allSatisfy { $0 == "-" }
        }
    }

    static func inlineMath(_ text: String) -> [(String, Bool, String, Bool)] {
        var parts: [(String, Bool, String, Bool)] = []
        var plain = "", math = "", opening: String?
        var inCode = false, i = 0
        let characters = Array(text)
        func flush() { if !plain.isEmpty { parts.append((plain, false, plain, true)); plain = "" } }
        while i < characters.count {
            let character = characters[i]
            let next = i + 1 < characters.count ? characters[i + 1] : nil
            if let marker = opening {
                let closed = (marker == "$" && character == "$") || (marker == "\\(" && character == "\\" && next == ")")
                if closed {
                    let end = marker == "$" ? "$" : "\\)"
                    if math.isEmpty { plain += marker + end } else { parts.append((math, true, marker + math + end, true)) }
                    math = ""; opening = nil; i += marker == "$" ? 1 : 2; continue
                }
                if character == "\\", let next { math.append(character); math.append(next); i += 2; continue }
                math.append(character); i += 1; continue
            }
            if character == "`" { inCode.toggle(); plain.append(character); i += 1; continue }
            if !inCode && character == "\\" && next == "(" { flush(); opening = "\\("; i += 2; continue }
            if !inCode && character == "$" { flush(); opening = "$"; i += 1; continue }
            if character == "\\", let next { plain.append(character); plain.append(next); i += 2; continue }
            plain.append(character); i += 1
        }
        if let opening { flush(); parts.append((math, true, opening + math, false)) }
        flush()
        return parts
    }
}
