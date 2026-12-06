import AppKit
import RebeccAICore
import SwiftMath
import SwiftUI

private final class MessageDisplayState: ObservableObject {
    @Published var showSource = false
}

struct ChatMessageView: View {
    let source: String
    let theme: InterfaceTheme
    let openLink: (URL) -> Void
    var streaming = false
    @StateObject private var display = MessageDisplayState()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if display.showSource {
                Button("Показать форматирование") { display.showSource = false }
                    .buttonStyle(.plain).font(InterfaceTypography.shared.body(12)).foregroundStyle(theme.primary)
            }
            if streaming || display.showSource || source.utf8.count > 100_000 {
                Text(streaming && Redesign.enabled ? source + "▍" : source).font(InterfaceTypography.shared.body(InterfaceTypeScale.chat, weight: Redesign.enabled ? 600 : 400))
                    .foregroundStyle(Redesign.enabled ? DesignTokens.current.color("messages.voice.text") : theme.text).textSelection(.enabled)
            } else {
                ForEach(Array(ChatMarkup.blocks(source).enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .text(let text): inline(text)
                    case .heading(let level, let text):
                        inline(text).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                            .padding(.top, level <= 2 ? 6 : 2)
                    case .list(let items):
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, item in inline(item) }
                        }
                    case .table(let rows): table(rows)
                    case .code(let language, let code): codeBlock(language: language, code: code)
                    case .math(let latex, let raw): formula(latex, raw: raw)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(theme.primary)
        .overlay(alignment: .topTrailing) {
            if !streaming && !Redesign.enabled {
                Button { copy(ChatCopy.message(source)) } label: {
                    Image(systemName: "doc.on.doc")
                        .font(InterfaceTypography.shared.body(12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.secondaryText)
                .padding(4)
                .help("Копировать сообщение как Markdown")
                .accessibilityLabel("Копировать сообщение")
                .accessibilityIdentifier("copy-message")
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard (try? DesktopLinkAction.validatedURL(url.absoluteString)) != nil else { return .discarded }
            openLink(url)
            return .handled
        })
        .contextMenu {
            Button("Копировать сообщение") { copy(ChatCopy.message(source)) }
            if !streaming { Button("Показать исходный текст") { display.showSource = true } }
        }
    }

    private func inline(_ source: String) -> some View {
        let pieces = ChatMarkup.inlineMath(source)
        let text = pieces.reduce(Text("")) { result, item in
            if item.1 {
                if item.3, let image = mathImage(item.0, mode: .text) { return result + Text(Image(nsImage: image)) }
                return result + Text(item.2)
            }
            let raw = item.0
            let attributed = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                                                 failurePolicy: .returnPartiallyParsedIfPossible))
            return result + (attributed.map(Text.init) ?? Text(raw))
        }
        return Group {
            if pieces.contains(where: { $0.1 }) {
                text.accessibilityElement(children: .ignore).accessibilityLabel(source)
            }
            else { text }
        }.font(InterfaceTypography.shared.body(InterfaceTypeScale.chat, weight: Redesign.enabled ? 600 : 400))
            .foregroundStyle(Redesign.enabled ? DesignTokens.current.color("messages.voice.text") : theme.text).textSelection(.enabled)
            .accessibilityActions {
                ForEach(Array(links(in: source).enumerated()), id: \.offset) { _, url in
                    Button("Открыть ссылку \(url.absoluteString)") { openLink(url) }
                }
            }
            .contextMenu {
                Button("Копировать сообщение") { copy(ChatCopy.message(source)) }
                Button("Показать исходный ответ") { display.showSource = true }
                ForEach(Array(pieces.filter { $0.1 && $0.3 }.enumerated()), id: \.offset) { index, item in
                    Button("Копировать формулу \(index + 1)") { copy(ChatCopy.formula(item.0)) }
                }
            }
    }

    private func links(in source: String) -> [URL] {
        guard let attributed = try? AttributedString(markdown: source,
                                                      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return [] }
        return attributed.runs.compactMap(\.link).filter { (try? DesktopLinkAction.validatedURL($0.absoluteString)) != nil }
    }

    private func table(_ rows: [[String]]) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, value in
                            inline(value).fontWeight(rowIndex == 0 ? .semibold : .regular)
                        }
                    }
                    if rowIndex == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                }
            }.padding(8)
        }.background(theme.fieldBackground, in: RoundedRectangle(cornerRadius: 6))
    }

    private func codeBlock(language: String, code: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language.isEmpty ? "Код" : language).font(InterfaceTypography.shared.body(12))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Button("Копировать") { copy(ChatCopy.code(code)) }.buttonStyle(.plain)
                    .font(InterfaceTypography.shared.body(12)).foregroundStyle(theme.primary)
            }
            ScrollView(.horizontal) {
                highlightedCode(code, language: language)
                    .font(Redesign.enabled ? InterfaceTypography.shared.mono(12) : .system(size: 13, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }.padding(10).background(theme.fieldBackground, in: RoundedRectangle(cornerRadius: 7))
    }

    private func highlightedCode(_ code: String, language: String) -> Text {
        let keywords: Set<String> = ["let", "var", "func", "if", "else", "return", "import", "class", "struct", "def", "for", "in", "print", "const", "function", "true", "false", "nil", "null"]
        guard !language.isEmpty, code.utf8.count <= 4_000 else { return Text(code) }
        var output = Text("")
        var token = ""
        func styled(_ word: String) -> Text {
            keywords.contains(word) ? Text(word).foregroundColor(theme.primary) : Text(word).foregroundColor(theme.text)
        }
        for ch in code {
            if ch.isLetter || ch.isNumber || ch == "_" { token.append(ch) }
            else { if !token.isEmpty { output = output + styled(token); token = "" }; output = output + Text(String(ch)).foregroundColor(theme.text) }
        }
        if !token.isEmpty { output = output + styled(token) }
        return output
    }

    @ViewBuilder private func formula(_ latex: String, raw: String) -> some View {
        if let image = mathImage(latex, mode: .display) {
            ScrollView(.horizontal) {
                Image(nsImage: image)
                    .accessibilityLabel("Формула: \(latex)")
                    .accessibilityAction(named: Text("Копировать формулу")) {
                        copy(ChatCopy.formula(latex))
                    }
                    .contextMenu {
                        Button("Копировать формулу") { copy(ChatCopy.formula(latex)) }
                    }
            }
            .frame(height: min(max(image.size.height, 32), 240))
        } else {
            Text(raw).font(.system(size: 14, design: .monospaced)).textSelection(.enabled)
        }
    }

    private func mathImage(_ latex: String, mode: MTMathUILabelMode) -> NSImage? {
        guard ChatMarkup.isSafeFormula(latex) else { return nil }
        let (error, image) = MTMathImage(latex: latex, fontSize: 19, textColor: .white, labelMode: mode).asImage()
        guard error == nil, let image, image.size.width <= 2048, image.size.height <= 512 else { return nil }
        return image
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
