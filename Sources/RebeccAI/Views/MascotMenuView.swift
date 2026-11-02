import SwiftUI

struct MascotMenuView: View {
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @ObservedObject var approvals: ApprovalCoordinator
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var windowState: ChatWindowState

    var body: some View {
        let theme = InterfaceTheme(palette: services.characterPalette)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Чат").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(ChatDragHandle { phase, point in windowState.drag?(phase, point) })
                Spacer()
                Button(windowState.expanded ? "Свернуть" : "Развернуть") { windowState.toggleExpansion?() }
                    .font(.caption)
                Button(windowState.detached ? "Прикрепить" : "Отделить") { windowState.toggleAttachment?() }
                    .font(.caption)
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть чат")
            }
            HStack(alignment: .top, spacing: 10) {
                if windowState.expanded { ChatMetricsStrip(chat: chat, services: services, theme: theme) }
                ChatTimeline(chat: chat, approvals: approvals, theme: theme)
            }
            if !chat.message.isEmpty {
                Text(chat.message).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if chat.canRetry { Button("Повторить запрос") { chat.retry() }.font(.caption) }
            HStack(alignment: .bottom) {
                ZStack(alignment: .topLeading) {
                    ChatInput(text: $chat.input, submit: { chat.send() }, escape: dismiss)
                    if chat.input.isEmpty {
                        Text("Напишите сообщение").font(.callout).foregroundStyle(.secondary)
                            .padding(.leading, 9).padding(.top, 5).allowsHitTesting(false)
                    }
                }.frame(minHeight: 42, maxHeight: 72)
                    .padding(6).background(theme.primary.opacity(0.1), in: CutCornerShape(cut: 6))
                if chat.busy { Button("Стоп") { chat.cancel() } }
                else {
                    Button("Отправить") { chat.send() }
                        .disabled(chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.background.opacity(0.97), in: CutCornerShape())
        .overlay(CutCornerShape().stroke(theme.stressAccent(services.stressLevel).opacity(0.7), lineWidth: 1))
        .foregroundStyle(.white)
        .onExitCommand(perform: dismiss)
    }
}
