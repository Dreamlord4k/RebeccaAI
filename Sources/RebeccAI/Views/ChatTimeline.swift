import SwiftUI

private struct ChatBottomKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private final class ChatScrollState: ObservableObject {
    @Published var followsBottom = true
}

struct ChatTimeline: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var approvals: ApprovalCoordinator
    let theme: InterfaceTheme
    var openLink: (URL) -> Void = { _ in }
    var status: String = ""
    var glitch: CGFloat = 0
    @StateObject private var scroll = ChatScrollState()

    var body: some View {
        let typography = InterfaceTypography.shared
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if let announcement = chat.announcement {
                            InterfaceCard(theme: theme) {
                                HStack(alignment: .top) {
                                    Text(announcement).font(typography.body(14)).textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Button { chat.announcement = nil } label: { Image(systemName: "xmark") }
                                        .buttonStyle(.plain).accessibilityLabel("Скрыть фразу")
                                }
                            }
                        }
                        ForEach(chat.lines) { line in lineView(line) }
                        if chat.busy && chat.streamedText.isEmpty {
                            InterfaceCard(theme: theme, glitch: glitch) {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small).tint(theme.primary)
                                    Text(chat.activity == .generating ? "Печатает…" : "Думает…")
                                        .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                                    Spacer(minLength: 0)
                                }
                            }
                            .accessibilityLabel(chat.activity == .generating ? "Ассистент печатает" : "Ассистент думает")
                        }
                        if !status.isEmpty {
                            InterfaceCard(theme: theme, glitch: glitch) {
                                Text(status).font(typography.body(13)).foregroundStyle(theme.secondaryText)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if !chat.streamedText.isEmpty {
                            lineView(ChatLine(role: "Ответ", text: chat.streamedText), streaming: true)
                        }
                        if let request = approvals.inlineRequest {
                            ApprovalView(request: request, allow: { approvals.allowInline() },
                                         cancel: { approvals.cancelInline() }, compact: true, theme: theme)
                                .frame(height: 300)
                                .background(theme.background, in: CutCornerShape())
                                .overlay(InterfaceBorder(color: theme.danger, secondary: theme.secondary, glitch: glitch))
                        }
                        choiceCards
                        Color.clear.frame(height: 1).id("bottom")
                            .background(GeometryReader { item in
                                Color.clear.preference(key: ChatBottomKey.self, value: item.frame(in: .named("chat-scroll")).maxY)
                            })
                    }.frame(maxWidth: .infinity)
                }.coordinateSpace(name: "chat-scroll").scrollIndicators(.visible)
                    .onPreferenceChange(ChatBottomKey.self) { scroll.followsBottom = $0 <= geometry.size.height + 28 }
                    .onChange(of: chat.lines.count) { if scroll.followsBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: status) { if scroll.followsBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: chat.streamedText) { if scroll.followsBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: approvals.inlineRequest?.id) { _, id in
                        if id != nil { DispatchQueue.main.async { proxy.scrollTo("bottom", anchor: .bottom) } }
                    }
                    .onChange(of: chat.websiteChoice != nil) { if scroll.followsBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: chat.applicationChoice != nil) { if scroll.followsBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: chat.intentChoice) { if scroll.followsBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
        }
        .font(typography.body(14))
        .foregroundStyle(theme.text)
    }

    @ViewBuilder private var choiceCards: some View {
        if chat.intentChoice {
            InterfaceCard(theme: theme, glitch: glitch) {
                HStack {
                    Button("Поговорить") { chat.send(intent: .conversation) }
                    Button("Выполнить") { chat.send(intent: .action) }
                    Button("Отмена") { chat.cancelIntent() }
                }.buttonStyle(InterfaceButtonStyle(color: theme.primary))
            }
        }
        if let choice = chat.websiteChoice {
            InterfaceCard(theme: theme, glitch: glitch) {
                VStack(alignment: .leading) {
                    ForEach(choice.candidates) { candidate in
                        Button("\(candidate.label) — \(candidate.address)") { chat.chooseWebsite(candidate) }
                    }
                    TextField("https://адрес сайта", text: $chat.websiteAddress)
                    Toggle("Запомнить адрес", isOn: $chat.rememberWebsite)
                    HStack {
                        Button("Открыть") { chat.submitWebsite() }
                        Button("Отмена") { chat.cancelWebsite() }
                    }
                }.buttonStyle(InterfaceButtonStyle(color: theme.primary))
            }
        }
        if let choice = chat.applicationChoice {
            InterfaceCard(theme: theme, glitch: glitch) {
                VStack(alignment: .leading) {
                    ForEach(choice.candidates) { candidate in
                        Button("\(candidate.label) — \(candidate.address)") { chat.chooseApplication(candidate) }
                    }
                    Button("Отмена") { chat.cancelChoice() }
                }.buttonStyle(InterfaceButtonStyle(color: theme.primary))
            }
        }
    }

    @ViewBuilder private func lineView(_ line: ChatLine, streaming: Bool = false) -> some View {
        if line.role == "Инструмент" {
            InterfaceCard(theme: theme, glitch: glitch) {
                Text("ИНСТРУМЕНТ · \(line.text)").font(InterfaceTypography.shared.body(13))
                    .foregroundStyle(theme.secondaryText).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack {
                if line.role == "Вы" { Spacer(minLength: 24) }
                Group {
                    if line.role == "Вы" {
                        VStack(alignment: .leading, spacing: 5) {
                            if !line.text.isEmpty {
                                Text(line.text).font(InterfaceTypography.shared.body(InterfaceTypeScale.chat)).textSelection(.enabled)
                            }
                            ChatAttachmentBadges(attachments: line.attachments, theme: theme)
                        }
                    } else {
                        ChatMessageView(source: line.text, theme: theme, openLink: openLink, streaming: streaming)
                    }
                }.padding(9)
                    .background((line.role == "Вы" ? theme.secondary : theme.primary).opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                if line.role != "Вы" { Spacer(minLength: 24) }
            }
        }
    }
}
