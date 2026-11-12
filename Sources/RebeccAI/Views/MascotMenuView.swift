import AppKit
import SwiftUI

struct MascotMenuView: View {
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @ObservedObject var approvals: ApprovalCoordinator
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var windowState: ChatWindowState
    @ObservedObject var voice: VoiceChatController
    @ObservedObject private var accessibility = InterfaceAccessibility.shared

    var body: some View {
        let theme = InterfaceTheme(palette: services.characterPalette)
        let typography = InterfaceTypography.shared
        let inputEmpty = chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSend = !inputEmpty || !chat.attachments.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Чат").font(typography.header(18)).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(ChatDragHandle { phase, point in windowState.drag?(phase, point) })
                    .contextMenu {
                        Button(windowState.detached ? "Прикрепить и сжать" : "Отделить и расширить") {
                            windowState.toggleAttachment?()
                        }
                        if windowState.detached {
                            Button(windowState.expanded ? "Свернуть" : "Развернуть") {
                                windowState.toggleExpansion?()
                            }
                        }
                        Divider()
                        Button("Новый чат") { chat.newChat() }
                    }
                    .accessibilityAction(named: Text(windowState.detached ? "Прикрепить и сжать" : "Отделить и расширить")) {
                        windowState.toggleAttachment?()
                    }
                Spacer()
                Button { chat.newChat() } label: {
                    Label("Новый чат", systemImage: "plus.bubble")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.plain)
                .font(typography.body(12))
                .help("Начать новый чат")
                .accessibilityLabel("Новый чат")
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть чат")
            }
            HStack(alignment: .top, spacing: 10) {
                if windowState.expanded { ChatMetricsStrip(chat: chat, services: services, theme: theme) }
                ChatTimeline(chat: chat, approvals: approvals, theme: theme,
                             openLink: { services.startSelectedWebsite(address: $0.absoluteString, fromHistory: false) },
                             revealFile: { url in
                                 guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return }
                                 NSWorkspace.shared.activateFileViewerSelecting([url])
                             },
                             status: services.status, glitch: services.interfaceGlitch)
            }
            if !chat.message.isEmpty {
                Text(chat.message).font(typography.body(13)).foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if chat.canRetry { Button("Повторить запрос") { chat.retry() }.font(typography.body(13)) }
            ChatAttachmentStrip(chat: chat, theme: theme)
            if voice.isActive || voice.notice != nil {
                VoiceCaptureStatusView(controller: voice, theme: theme)
            }
            if let notice = voice.notice, !voice.isActive {
                Text(notice).font(typography.body(12)).foregroundStyle(theme.secondaryText)
            }
            HStack(spacing: 8) {
                Text("Режим")
                    .font(typography.body(12))
                    .foregroundStyle(theme.secondaryText)
                Picker("Режим сообщения", selection: $chat.messageThinkingChoice) {
                    ForEach(ChatThinkingChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)
                .disabled(chat.busy)
                .help(chat.automaticThinkingHint)
                .accessibilityLabel("Режим thinking для следующего сообщения")
                .accessibilityHint(chat.automaticThinkingHint)
                if chat.messageThinkingChoice != .automatic {
                    Text("на один ответ")
                        .font(typography.body(12))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            HStack(alignment: .bottom) {
                Button { chat.chooseAttachments() } label: { Image(systemName: "paperclip") }
                    .buttonStyle(.plain).accessibilityLabel("Приложить файл")
                MicHoldButton(controller: voice, theme: theme)
                ChatInput(text: $chat.input, submit: { chat.send() }, escape: dismiss, accent: theme.primary,
                          onFiles: { chat.addAttachments(urls: $0) },
                          onImageData: { chat.addAttachment(data: $0, name: $1) },
                          onSelectionChange: { voice.inputSelection = $0 })
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(6).background(theme.primary.opacity(0.1), in: CutCornerShape(cut: 6))
                if chat.busy { Button("Стоп") { chat.cancel() }.buttonStyle(InterfaceButtonStyle(color: theme.danger)) }
                else {
                    Button("Отправить") { chat.send() }
                        .buttonStyle(InterfaceButtonStyle(color: theme.secondary, enabled: canSend))
                        .disabled(!canSend)
                }
            }
        }
        .font(typography.body(14))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                theme.background.opacity(accessibility.reduceTransparency ? 1 : 0.97)
                InterfaceScanlines()
            }.clipShape(CutCornerShape())
        }
        .overlay(InterfaceBorder(color: theme.stressAccent(services.stressLevel), secondary: theme.secondary, glitch: services.interfaceGlitch))
        .foregroundStyle(theme.text)
        .tint(theme.primary)
        .onAppear {
            voice.bind(text: $chat.input,
                       chatID: { chat.sessionID })
        }
        .onChange(of: chat.input) { _, newValue in
            voice.noteManualEdit(newValue)
        }
        .onExitCommand {
            if !voice.handleEscape() { dismiss() }
        }
        .onDisappear { voice.cancelIfActive() }
    }
}
