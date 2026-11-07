import Foundation

let cases: [(String, String)] = [
    ("russian", "Привет, **мир** и [ссылка](https://example.com)."),
    ("list", "- один\n- два"),
    ("table", "| Имя | Значение |\n| --- | --- |\n| CPU | 34% |"),
    ("code", "```swift\nlet x = 1\n```"),
    ("unclosed", "Незакрытый **текст и `код"),
    ("math", "Энергия $E=mc^2$ и $$\\frac{1}{2}$$"),
    ("hostile", "<script>alert(1)</script> ![x](https://example.com/pixel.png)"),
    ("large", String(repeating: "Русский **текст** и `код`.\n", count: 4000))
]
let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
for (name, source) in cases {
    let start = ProcessInfo.processInfo.systemUptime
    do {
        let parsed = try AttributedString(markdown: source, options: options)
        let output = String(parsed.characters)
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        print("\(name): input=\(source.utf8.count) output=\(output.utf8.count) runs=\(parsed.runs.count) ms=\(String(format: "%.1f", elapsed))")
        if name != "large" { print("  " + output.replacingOccurrences(of: "\n", with: "\\n")) }
    } catch {
        print("\(name): error=\(error)")
    }
}
