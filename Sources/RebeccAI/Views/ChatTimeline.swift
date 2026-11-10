import RebeccAICore
import SwiftUI

private struct ChatBottomKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct ChatTimeline: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var approvals: ApprovalCoordinator
    let theme: InterfaceTheme
    var openLink: (URL) -> Void = { _ in }
    var revealFile: (URL) -> Void = { _ in }
    var status: String = ""
    var glitch: CGFloat = 0
    @StateObject private var scroll = ChatScrollPolicy()

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                timeline(proxy: proxy, size: geometry.size)
            }
        }
        .font(InterfaceTypography.shared.body(14))
        .foregroundStyle(theme.text)
    }

    private func timeline(proxy: ScrollViewProxy, size: CGSize) -> some View {
        ScrollView {
            timelineContent
        }
        .coordinateSpace(name: "chat-scroll")
        .scrollIndicators(.visible)
        .onPreferenceChange(ChatBottomKey.self) { maxY in
            scroll.viewportChanged(isAtBottom: maxY <= size.height + 28)
        }
        .onAppear {
            guard !scroll.hasOpened else { return }
            scroll.markOpened()
            DispatchQueue.main.async { scrollToBottom(proxy) }
        }
        .onChange(of: chat.lines.count) { oldCount, newCount in
            scroll.linesChanged(from: oldCount, to: newCount)
            if scroll.followsBottom { scrollToBottom(proxy) }
        }
        .onChange(of: size.height) {
            if scroll.followsBottom { scrollToBottom(proxy) }
        }
        .onChange(of: status) { if scroll.followsBottom { scrollToBottom(proxy) } }
        .onChange(of: chat.streamedText) { _, text in
            scroll.streamChanged(hasText: !text.isEmpty)
            if scroll.followsBottom { scrollToBottom(proxy) }
        }
        .onChange(of: approvals.inlineRequest?.id) { _, id in
            if id != nil { DispatchQueue.main.async { scrollToBottom(proxy) } }
        }
        .onChange(of: hasChoice) { if scroll.followsBottom { scrollToBottom(proxy) } }
        .overlay(alignment: .bottomTrailing) {
            if scroll.showsNewContent {
                newContentButton(proxy)
            }
        }
    }

    private var hasChoice: Bool {
        chat.intentChoice || chat.websiteChoice != nil || chat.applicationChoice != nil
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("bottom", anchor: .bottom)
    }

    @ViewBuilder private var timelineContent: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            if let announcement = chat.announcement {
                announcementCard(announcement)
            }
            ForEach(chat.lines) { line in lineView(line) }
            if chat.busy && chat.streamedText.isEmpty {
                busyCard
            }
            if !status.isEmpty {
                statusCard
            }
            if !chat.streamedText.isEmpty {
                lineView(ChatLine(role: "Ответ", text: chat.streamedText), streaming: true)
            }
            if let request = approvals.inlineRequest {
                approvalCard(request)
            }
            choiceCards
            bottomMarker
        }.frame(maxWidth: .infinity)
    }

    private func announcementCard(_ announcement: String) -> some View {
        InterfaceCard(theme: theme) {
            HStack(alignment: .top) {
                Text(announcement).font(InterfaceTypography.shared.body(14)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { chat.announcement = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Скрыть фразу")
            }
        }
    }

    private var busyCard: some View {
        InterfaceCard(theme: theme, glitch: glitch) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(theme.primary)
                Text(chat.activity == .generating ? "Печатает…" : "Думает…")
                    .font(InterfaceTypography.shared.body(13)).foregroundStyle(theme.secondaryText)
                Spacer(minLength: 0)
            }
        }
        .accessibilityLabel(chat.activity == .generating ? "Ассистент печатает" : "Ассистент думает")
    }

    private var statusCard: some View {
        InterfaceCard(theme: theme, glitch: glitch) {
            Text(status).font(InterfaceTypography.shared.body(13)).foregroundStyle(theme.secondaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func approvalCard(_ request: ApprovalRequest) -> some View {
        ApprovalView(request: request, allow: { approvals.allowInline() },
                     cancel: { approvals.cancelInline() }, compact: true, theme: theme)
            .frame(height: 300)
            .background(theme.background, in: CutCornerShape())
            .overlay(InterfaceBorder(color: theme.danger, secondary: theme.secondary, glitch: glitch))
    }

    private var bottomMarker: some View {
        Color.clear.frame(height: 1).id("bottom")
            .background(GeometryReader { item in
                Color.clear.preference(key: ChatBottomKey.self, value: item.frame(in: .named("chat-scroll")).maxY)
            })
    }

    private func newContentButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            scroll.scrolledToBottom()
            proxy.scrollTo("bottom", anchor: .bottom)
        } label: {
            HStack(spacing: 5) {
                Text(scroll.indicatorTitle).font(InterfaceTypography.shared.body(12, weight: 500))
                Image(systemName: "arrow.down")
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(theme.primary.opacity(0.92), in: Capsule())
            .foregroundStyle(theme.background)
        }
        .buttonStyle(.plain)
        .padding(10)
        .accessibilityLabel(scroll.indicatorTitle)
        .accessibilityHint("Прокрутить к последнему сообщению")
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
        if line.role == "Действие" || line.role == "Инструмент" {
            InterfaceCard(theme: theme, accent: actionTint(line.outcome), glitch: glitch) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(actionLabel(line.outcome)).font(InterfaceTypography.shared.body(12, weight: 500))
                        .foregroundStyle(actionTint(line.outcome))
                    Text(line.text).font(InterfaceTypography.shared.body(13))
                        .foregroundStyle(theme.secondaryText).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !line.links.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(line.links) { link in
                                Button {
                                    let url = link.kind == .file
                                        ? URL(fileURLWithPath: link.address)
                                        : URL(string: link.address)
                                    guard let url else { return }
                                    if link.kind == .file { revealFile(url) } else { openLink(url) }
                                } label: {
                                    Label(link.title, systemImage: link.kind == .url ? "link" : "doc")
                                        .font(InterfaceTypography.shared.body(12))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(theme.primary)
                                .accessibilityLabel(link.kind == .url
                                                    ? "Открыть ссылку \(link.title)"
                                                    : "Показать файл \(link.title) в Finder")
                            }
                        }
                    }
                }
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

    private func actionTint(_ outcome: PresentationResult.Outcome?) -> Color {
        switch outcome {
        case .failed, .declined: return theme.danger
        case .partial, .needsClarification: return theme.secondary
        default: return theme.primary
        }
    }

    private func actionLabel(_ outcome: PresentationResult.Outcome?) -> String {
        switch outcome {
        case .success: return "ДЕЙСТВИЕ"
        case .partial: return "ЧАСТИЧНО"
        case .failed: return "ОШИБКА"
        case .declined: return "ОТМЕНЕНО"
        case .needsClarification: return "УТОЧНЕНИЕ"
        case nil: return "ДЕЙСТВИЕ"
        }
    }
}
