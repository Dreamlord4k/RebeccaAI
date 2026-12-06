import SwiftUI

@MainActor
final class ComposerPresentation: ObservableObject { @Published var modeOpen = false }

struct RedesignComposer: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var voice: VoiceChatController
    let theme: InterfaceTheme
    let dismiss: () -> Void
    @ObservedObject var presentation: ComposerPresentation
    var interactive = true
    var expanded = false
    private var t: DesignTokens { .current }
    private var canSend: Bool { !chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chat.attachments.isEmpty }
    var body: some View {
        VStack(spacing: 6) {
            if chat.attachmentBusy || !chat.attachments.isEmpty || chat.attachmentError != nil {
                ChatAttachmentStrip(chat: chat, theme: theme)
            }
            VStack(spacing: 4) {
                ChatInput(text: $chat.input, submit: send, escape: dismiss, accent: theme.primary,
                          onFiles: { if interactive { chat.addAttachments(urls: $0) } },
                          onImageData: { if interactive { chat.addAttachment(data: $0, name: $1) } },
                          onSelectionChange: { voice.inputSelection = $0 })
                    .fixedSize(horizontal: false, vertical: true)
                    .overlay(alignment: .topLeading) {
                        if chat.input.isEmpty {
                            Text("Напишите сообщение").font(InterfaceTypography.shared.body(15, weight: 600))
                                .foregroundStyle(t.color("color.text.dim")).padding(4).allowsHitTesting(false)
                        }
                    }
                HStack(spacing: 8) {
                    MicHoldButton(controller: voice, theme: theme)
                    Button { if interactive { chat.chooseAttachments() } } label: {
                        Image(systemName: "paperclip").font(.system(size: 14)).frame(width:28,height:28).modifier(TokenFocusOutline())
                    }.buttonStyle(.plain).accessibilityLabel("Приложить файл")
                    Button { presentation.modeOpen.toggle() } label: {
                        Text(contextText).font(InterfaceTypography.shared.mono(10))
                            .foregroundStyle(t.color("color.text.dim"))
                    }.buttonStyle(.plain).fixedSize().disabled(chat.busy || voice.isActive)
                        .accessibilityLabel("Контекст и режим ответа")
                        .accessibilityValue(chat.automaticThinkingHint)
                        .help(contextHelp)
                    Spacer(minLength: 0)
                    Button {
                        if interactive { presentation.modeOpen = false; if chat.busy { chat.cancel() } else { chat.send() } }
                    } label: {
                        Image(systemName: chat.busy ? "stop.fill" : "arrow.up")
                            .font(.system(size: 12, weight: .semibold)).frame(width: 26, height: 24)
                            .background(canSend || chat.busy ? t.color("composer.send.fill") : t.color("color.surface.raised"))
                            .foregroundStyle(t.color("composer.send.glyph")).padding(2).contentShape(Rectangle()).modifier(TokenFocusOutline())
                    }.buttonStyle(.plain).disabled(!chat.busy && !canSend)
                        .accessibilityLabel(chat.busy ? "Остановить ответ" : "Отправить сообщение")
                }.frame(height: 24).foregroundStyle(t.color("color.accent.teal"))
            }.padding(.horizontal, 10).padding(.vertical, 5)
                .background(t.color("composer.well.fill"))
                .overlay(Rectangle().stroke(t.color("composer.well.border"), lineWidth: 1))
        }.padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: t.rowHeight(expanded ? "expanded" : "chat", expanded ? "main.composer" : "composer"))
            .background(t.color("composer.shell.fill"))
            .onChange(of:voice.isActive) { _, active in if active { presentation.modeOpen=false } }
            .overlay(alignment: .top) { Hairline(color: t.color("composer.shell.border")) }
            .overlay(alignment: .topLeading) {
                if presentation.modeOpen {
                    ThinkingModePopover(chat: chat) { presentation.modeOpen = false }
                        .offset(x: 14, y: -131)
                }
            }
    }
    private func send() { if interactive { presentation.modeOpen = false; chat.send() } }
    private var contextText: String {
        if let used = chat.estimatedContext, let limit = chat.estimatedContextLimit, limit > 0 {
            return "\(min(100, Int((Double(used) / Double(limit) * 100).rounded())))%"
        }
        return chat.messageThinkingChoice == .automatic ? "AUTO" : chat.messageThinkingChoice == .fast ? "БЫСТРО" : "ПОДУМАТЬ"
    }
    private var contextHelp: String {
        let count = chat.estimatedContext.map(String.init) ?? "нет данных"
        return "Оценка контекста: \(count). \(chat.automaticThinkingHint)"
    }
}

struct ThinkingModePopover: View {
    @ObservedObject var chat: ChatViewModel
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("РЕЖИМ").font(InterfaceTypography.shared.mono(10)).foregroundStyle(DesignTokens.current.legibleDim(over:DesignTokens.current.color("color.surface.raised")))
            ForEach(ChatThinkingChoice.allCases) { choice in
                Button {
                    if !chat.busy { chat.messageThinkingChoice = choice; close() }
                } label: {
                    HStack {
                        Text(choice.title)
                        Spacer(minLength: 0)
                        if choice == chat.messageThinkingChoice { Image(systemName: "checkmark") }
                    }.font(InterfaceTypography.shared.mono(10)).frame(height: 28).contentShape(Rectangle()).modifier(TokenFocusOutline())
                }.buttonStyle(.plain)
                    .foregroundStyle(DesignTokens.current.color(choice == chat.messageThinkingChoice ? "color.accent.teal" : "color.text.secondary"))
                    .accessibilityValue(choice == chat.messageThinkingChoice ? "Выбрано" : "")
            }
        }.padding(9).frame(width: 138, height: 123)
            .background(DesignTokens.current.color("color.surface.raised"))
            .overlay(Rectangle().stroke(DesignTokens.current.color("color.line.strong"), lineWidth: 1))
            .onExitCommand(perform: close)
    }
}
