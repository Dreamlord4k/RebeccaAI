import AppKit
import SwiftUI

struct RedesignChatPanel: View {
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @ObservedObject var approvals: ApprovalCoordinator
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var windowState: ChatWindowState
    @ObservedObject var voice: VoiceChatController
    var openMenu: () -> Void = {}
    var interactive = true
    var voicePreview:AnyView?
    @StateObject private var presentation = ComposerPresentation()
    @StateObject private var history = HistoryPresentation()
    private var t: DesignTokens { .current }
    private var theme: InterfaceTheme { InterfaceTheme(palette: nil) }
    private var empty: Bool { chat.lines.isEmpty && !chat.busy && !chat.intentChoice && chat.websiteChoice == nil && chat.applicationChoice == nil && chat.taskCard == nil && chat.announcement == nil }
    var body: some View {
        GeometryReader { geometry in
        VStack(spacing: 0) {
            if windowState.expanded {
                expandedHeader
            } else { header }
            HStack(spacing:0) {
                if windowState.expanded && geometry.size.width >= 640 {
                    RedesignHistory(chat:chat,state:history,interactive:interactive)
                        .frame(width:min(268,geometry.size.width-420))
                }
                VStack(spacing:0) {
            ZStack {
                ChatTimeline(chat: chat, approvals: approvals, theme: theme,
                    openLink: { if interactive { services.startSelectedWebsite(address: $0.absoluteString, fromHistory: false) } },
                    revealFile: { url in
                        guard interactive, url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return }
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }, status: services.status, markRoot: services.characterAssetsURL, expanded: windowState.expanded)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                if empty {
                    VStack(spacing: 16) {
                        PixelMark(directory: services.characterAssetsURL, size: 44)
                        Rectangle().fill(theme.primary).frame(width: 36, height: 2)
                    }.allowsHitTesting(false).accessibilityLabel("Пустой чат")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(t.color("color.surface.thread"))
            if !chat.message.isEmpty && !chat.busy {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(chat.message).font(InterfaceTypography.shared.body(12)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if chat.canRetry { Button("Повторить запрос") { if interactive { chat.retry() } }.buttonStyle(TokenButtonStyle()) }
                    }.padding(10)
                }.frame(maxHeight: 90).foregroundStyle(t.color("color.text.secondary"))
            }
            RedesignComposer(chat: chat, voice: voice, theme: theme, dismiss: handleEscape, presentation: presentation, interactive: interactive, expanded: windowState.expanded)
                .overlay(alignment:.top) {
                    voiceContent.padding(.horizontal,14)
                        .alignmentGuide(.top) { $0[.bottom]+12 }
                }
            if !windowState.expanded { footer }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .panelSurface()
            .onAppear { voice.bind(text: $chat.input, chatID: { chat.sessionID }) }
            .onChange(of: chat.input) { _, value in voice.noteManualEdit(value) }
            .onExitCommand(perform:handleEscape)
            .accessibilityAction(named:Text(windowState.detached ? "Прикрепить и сжать" : "Отделить и расширить")) {
                if interactive { windowState.toggleAttachment?() }
            }
            .onDisappear { voice.cancelIfActive() }
        }
    }
    private func handleEscape() {
        if presentation.modeOpen { presentation.modeOpen = false }
        else if !voice.handleEscape() { dismiss() }
    }
    private var expandedHeader: some View {
        HStack(spacing:10) {
            Button(action:dismiss) { Image(systemName:"xmark").frame(width:28,height:28).modifier(TokenFocusOutline()) }.accessibilityLabel("Закрыть чат")
            Button { windowState.minimize?() } label: { Image(systemName:"minus").frame(width:28,height:28).modifier(TokenFocusOutline()) }.accessibilityLabel("Свернуть окно")
            Button(action:openMenu) { PixelMark(directory:services.characterAssetsURL,size:14).frame(width:28,height:28).modifier(TokenFocusOutline()) }.accessibilityLabel("Меню чата")
                .contextMenu { headerActions }
            Color.clear.overlay(ChatDragHandle { phase,point in if interactive { windowState.drag?(phase,point) } })
            Text(chat.requestModelName ?? services.settings?.model.name ?? "Модель не выбрана")
                .font(InterfaceTypography.shared.mono(10)).lineLimit(1).truncationMode(.middle).frame(maxWidth:200)
        }.buttonStyle(.plain).padding(.horizontal,10).frame(height:t.rowHeight("expanded","titleBar"))
            .foregroundStyle(t.color("color.text.secondary")).background(t.color("color.surface.statusStrip"))
    }
    @ViewBuilder private var voiceContent:some View {
        if let voicePreview { voicePreview }
        else if showsVoice { RedesignVoiceOverlay(controller:voice) }
    }
    private var showsVoice: Bool {
        if case .error = voice.state { return true }
        return voice.isActive
    }
    private var header: some View {
        VStack(spacing: 7) {
            HStack {
                Button(action: openMenu) {
                    PixelMark(directory: services.characterAssetsURL, size: 20).frame(width: 24, height: 24)
                        .overlay(Rectangle().stroke(t.color("color.accent.teal-line"), lineWidth: 1))
                        .frame(width:28,height:28).contentShape(Rectangle()).modifier(TokenFocusOutline())
                }.buttonStyle(.plain).accessibilityLabel("Меню чата")
                    .contextMenu { headerActions }
                Color.clear.frame(maxWidth: .infinity).frame(height: 24)
                    .overlay(ChatDragHandle { phase, point in if interactive { windowState.drag?(phase, point) } })
                    .accessibilityLabel("Перетащить чат")
            }.frame(height: 24)
            HStack(spacing: 0) {
                Rectangle().fill(theme.primary).frame(width: 150, height: 3)
                Rectangle().fill(t.color("color.accent.teal-line")).frame(height: 1)
            }.frame(height: 4).accessibilityHidden(true)
        }.padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 8)
            .frame(height: t.rowHeight("chat", "header")).background(t.color("color.surface.chatHeader"))
            .accessibilityAction(named: Text("Закрыть чат"), dismiss)
    }
    @ViewBuilder private var headerActions:some View {
        Button("Новый чат") { if interactive { chat.newChat() } }.disabled(chat.busy)
        Button(windowState.detached ? "Прикрепить и сжать" : "Отделить и расширить") { if interactive { windowState.toggleAttachment?() } }
        if windowState.detached {
            Button(windowState.expanded ? "Сжать окно" : "Развернуть окно") { if interactive { windowState.toggleExpansion?() } }
        }
        Button("Закрыть чат",action:dismiss)
    }
    private var footer: some View {
        HStack(spacing: 8) {
            Text(chat.requestModelName ?? services.settings?.model.name ?? "Модель не выбрана").lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Text("ЛОКАЛЬНО").tracking(1)
        }.font(InterfaceTypography.shared.mono(10)).foregroundStyle(t.color("color.text.dim"))
            .padding(.horizontal, 10).frame(height: t.rowHeight("chat", "foot"))
            .background(t.color("color.surface.foot"))
    }
}
