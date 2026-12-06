import RebeccAICore
import SwiftUI

struct RedesignMessageRow: View {
    let line: ChatLine
    let theme: InterfaceTheme
    var directory: URL?
    var streaming = false
    var expanded = false
    let openLink: (URL) -> Void
    private var t: DesignTokens { .current }
    private var mine: Bool { line.role == "Вы" }
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if mine { Spacer(minLength: 12) }
            VStack(alignment: .leading, spacing: 6) {
                if !mine {
                    HStack(spacing: 5) {
                        PixelMark(directory: directory, state: streaming ? .writing : .idle, size: 8)
                        if let date = line.timestamp {
                            Text(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                                .font(InterfaceTypography.shared.mono(10))
                        }
                    }.foregroundStyle(t.color("color.accent.teal-mint"))
                }
                if mine {
                    Text(line.text).font(InterfaceTypography.shared.body(15, weight: 600))
                        .foregroundStyle(t.color("messages.mine.text")).textSelection(.enabled)
                    ChatAttachmentBadges(attachments: line.attachments, theme: theme)
                } else {
                    ChatMessageView(source: line.text, theme: theme, openLink: openLink, streaming: streaming)
                }
            }
            .lineSpacing(3.75)
            .padding(.horizontal, mine ? 14 : 12).padding(.vertical, 10)
            .frame(maxWidth: mine ? 340 : expanded ? 648 : 340, alignment: .leading)
            .background(t.color(mine ? "messages.mine.fill" : "messages.voice.fill"), in: BubbleShape(mine: mine))
            .overlay(BubbleShape(mine: mine).stroke(t.color(mine ? "messages.mine.stroke" : "messages.voice.stroke"), lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(mine ? "Сообщение пользователя" : line.role == "Факт" ? "Факт" : "Ответ ассистента")
            if !mine { Spacer(minLength: 0) }
        }.padding(.trailing, mine ? 12 : 0)
    }
}

struct RedesignToolRow: View {
    let line: ChatLine
    let openLink: (URL) -> Void
    let revealFile: (URL) -> Void
    @StateObject private var disclosure = ToolRowDisclosure()
    private var t: DesignTokens { .current }
    private var state: String {
        switch line.outcome {
        case .success: "ГОТОВО"
        case .failed: "ОШИБКА"
        case .declined: "ОТМЕНЕНО"
        case .partial: "ЧАСТИЧНО"
        case .needsClarification: "УТОЧНЕНИЕ"
        case nil: "ИДЁТ"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { disclosure.expanded.toggle() } label: {
                HStack(spacing: 8) {
                    Rectangle().stroke(t.color("actions.mark.stroke"), lineWidth: 1).frame(width: 7, height: 7)
                        .overlay { if line.outcome == nil { Rectangle().fill(t.color("color.accent.teal")).frame(width: 2, height: 2) } }
                    Text(line.toolName ?? "ДЕЙСТВИЕ").foregroundStyle(t.color("actions.colors.tool"))
                    Text(line.outcome == nil ? "" : line.text).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(t.color("actions.colors.arg"))
                    Spacer(minLength: 0)
                    Text(state).foregroundStyle(t.color(line.outcome == .failed ? "actions.colors.error" : "actions.colors.state"))
                }.font(InterfaceTypography.shared.mono(10)).frame(minHeight:28).contentShape(Rectangle()).modifier(TokenFocusOutline())
            }.buttonStyle(.plain).help(line.text)
                .accessibilityLabel("\(line.toolName ?? "Действие"): \(state)")
                .accessibilityHint("Показать подробности результата")
            if disclosure.expanded {
                Text(line.text).font(InterfaceTypography.shared.body(13)).textSelection(.enabled)
                    .foregroundStyle(t.color("color.text.secondary"))
                ForEach(line.links) { link in
                    Button(link.title) {
                        if link.kind == .file { revealFile(URL(fileURLWithPath: link.address)) }
                        else if let url = URL(string: link.address) { openLink(url) }
                    }.buttonStyle(TokenButtonStyle())
                }
            }
        }
    }
}
private final class ToolRowDisclosure: ObservableObject { @Published var expanded = false }

struct RedesignDateDivider: View {
    let date: Date
    var body: some View {
        HStack(spacing: 10) {
            Text(Calendar.current.isDateInToday(date) ? "СЕГОДНЯ" : date.formatted(.dateTime.day().month().locale(Locale(identifier: "ru_RU"))).uppercased())
                .font(InterfaceTypography.shared.mono(10)).tracking(1)
            Hairline()
        }.foregroundStyle(DesignTokens.current.color("color.text.dim")).padding(.vertical, 8)
    }
}
