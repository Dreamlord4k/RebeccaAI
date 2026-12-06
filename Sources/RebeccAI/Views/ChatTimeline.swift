import RebeccAICore
import SwiftUI

struct ChatTimeline: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var approvals: ApprovalCoordinator
    let theme: InterfaceTheme
    var openLink: (URL) -> Void = { _ in }
    var revealFile: (URL) -> Void = { _ in }
    var status: String = ""
    var glitch: CGFloat = 0
    var markRoot: URL?
    var expanded = false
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
            timelineContent(availableHeight:size.height).frame(minHeight: Redesign.enabled && (expanded || chat.lines.isEmpty) ? size.height : nil, alignment:expanded ? .bottom : .center)
        }
        .coordinateSpace(name: "chat-scroll")
        .scrollIndicators(.visible)
        .accessibilityIdentifier("chat-timeline")
        .accessibilityValue(scroll.showsNewContent ? "new" : (scroll.followsBottom ? "bottom" : "reading"))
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

    @ViewBuilder private func timelineContent(availableHeight:CGFloat)->some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            if let announcement = chat.announcement {
                announcementCard(announcement)
            }
            ForEach(Array(chat.lines.enumerated()), id: \.element.id) { index, line in
                if Redesign.enabled, let date = line.timestamp,
                   index == 0 || chat.lines[index - 1].timestamp.map({ !Calendar.current.isDate($0, inSameDayAs: date) }) == true {
                    RedesignDateDivider(date: date)
                }
                lineView(line)
            }
            if let card = chat.taskCard {
                taskCardView(card)
            }
            if chat.busy && chat.streamedText.isEmpty {
                busyCard
            }
            if !status.isEmpty {
                statusCard
            }
            if !chat.streamedText.isEmpty {
                lineView(ChatLine(role: "Ответ", text: chat.streamedText, timestamp: chat.lines.last(where: { $0.role == "Вы" })?.timestamp), streaming: true)
            }
            if let request = approvals.inlineRequest {
                approvalCard(request,height:availableHeight)
            }
            choiceCards
            bottomMarker
        }
        .frame(maxWidth: .infinity)
        .background(ChatScrollObserver { atBottom in
            scroll.viewportChanged(isAtBottom: atBottom)
        })
    }

    private func taskCardView(_ card: TaskCardState) -> some View {
        InterfaceCard(theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Задачи на \(TaskDate.display(card.date))")
                        .font(InterfaceTypography.shared.body(14, weight: 600))
                    Text(card.source == .obsidian ? "Obsidian daily" : "локально")
                        .font(InterfaceTypography.shared.body(10))
                        .foregroundStyle(theme.secondaryText)
                    Spacer(minLength: 0)
                    Button { Task { await chat.closeTaskCard() } } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Закрыть задачи")
                }
                if card.tasks.isEmpty {
                    Text("На эту дату задач нет.")
                        .font(InterfaceTypography.shared.body(13))
                        .foregroundStyle(theme.secondaryText)
                } else {
                    ForEach(card.tasks) { task in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Button {
                                Task { await chat.toggleTask(number: task.order) }
                            } label: {
                                Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(task.isCompleted ? theme.primary : theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(task.isCompleted ? "Снять отметку с задачи \(task.order)" : "Отметить задачу \(task.order) выполненной")
                            Text("\(task.order). \(task.title)")
                                .font(InterfaceTypography.shared.body(13))
                                .strikethrough(task.isCompleted)
                                .foregroundStyle(task.isCompleted ? theme.secondaryText : theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            if task.isMoved {
                                Text("перенесено")
                                    .font(InterfaceTypography.shared.body(10))
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                }
                if !card.message.isEmpty {
                    Text(card.message)
                        .font(InterfaceTypography.shared.body(11))
                        .foregroundStyle(theme.secondaryText)
                }
                HStack {
                    Button("Обновить") { Task { await chat.refreshTaskCard() } }
                        .buttonStyle(InterfaceButtonStyle(color: theme.secondary))
                        .accessibilityLabel("Обновить задачи")
                }
            }
        }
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

    @ViewBuilder private var busyCard: some View {
        if Redesign.enabled {
            VStack(spacing: 12) {
                PixelMark(directory: markRoot, state: .thinking, size: 22)
                if chat.message.localizedCaseInsensitiveContains("загру") {
                    Text("ЗАГРУЗКА").font(InterfaceTypography.shared.mono(12)).tracking(4)
                    Hairline().frame(width: 150)
                    Text("Первый ответ может занять время").font(InterfaceTypography.shared.mono(10))
                }
            }.foregroundStyle(DesignTokens.current.color("color.text.secondary"))
                .frame(maxWidth: .infinity, minHeight: chat.lines.isEmpty ? 420 : 64)
                .accessibilityElement(children: .ignore).accessibilityLabel("Подготовка ответа")
        } else {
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
    }

    private var statusCard: some View {
        InterfaceCard(theme: theme, glitch: glitch) {
            Text(status).font(InterfaceTypography.shared.body(13)).foregroundStyle(theme.secondaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func approvalCard(_ request:ApprovalRequest,height:CGFloat)->some View {
        let view=ApprovalView(request:request,allow:{ approvals.allowInline(id:request.id) },
                              cancel:{ approvals.cancelInline(id:request.id) },compact:true,theme:theme)
        if Redesign.enabled {
            view.frame(maxWidth:360).frame(height:min(400,max(220,height-32)))
        } else {
            view.frame(height:300).background(theme.background,in:CutCornerShape())
                .overlay(InterfaceBorder(color:theme.danger,secondary:theme.secondary,glitch:glitch))
        }
    }

    private var bottomMarker: some View {
        Color.clear.frame(height: 1).id("bottom")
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
        if Redesign.enabled {
            if line.role == "Действие" || line.role == "Инструмент" {
                RedesignToolRow(line: line, openLink: openLink, revealFile: revealFile)
            } else {
                RedesignMessageRow(line: line, theme: theme, directory: markRoot,
                                   streaming: streaming, expanded: expanded, openLink: openLink)
            }
        } else if line.role == "Действие" || line.role == "Инструмент" {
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
