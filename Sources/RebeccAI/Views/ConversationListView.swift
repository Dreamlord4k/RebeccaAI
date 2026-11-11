import RebeccAICore
import SwiftUI

private final class ConversationDeletePrompt: ObservableObject {
    @Published var entry: ConversationIndexEntry?
}

struct ConversationListView: View {
    @ObservedObject var chat: ChatViewModel
    let theme: InterfaceTheme
    @StateObject private var deletePrompt = ConversationDeletePrompt()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Чаты").font(InterfaceTypography.shared.header(18))
                    Text("История хранится локально. Новый чат не удаляет старые.")
                        .font(InterfaceTypography.shared.body(12))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button("Новый чат") { chat.newChat() }
                    .buttonStyle(InterfaceButtonStyle(color: theme.secondary, enabled: !chat.busy))
                    .disabled(chat.busy)
            }
            if let error = chat.conversationError {
                Text(error).font(InterfaceTypography.shared.body(12))
                    .foregroundStyle(theme.danger).textSelection(.enabled)
            }
            if chat.conversations.isEmpty {
                Text("Сохранённых чатов пока нет.")
                    .font(InterfaceTypography.shared.body(13))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(chat.conversations) { entry in
                            row(entry)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await chat.refreshConversationList() }
        .alert("Удалить чат?", isPresented: deletePresented) {
            Button("Удалить", role: .destructive) {
                guard let entry = deletePrompt.entry else { return }
                deletePrompt.entry = nil
                Task { await chat.deleteConversation(entry.id) }
            }
            Button("Отмена", role: .cancel) { deletePrompt.entry = nil }
        } message: {
            Text("«\(deletePrompt.entry?.title ?? "")» будет удалён без возможности восстановления.")
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(get: { deletePrompt.entry != nil },
                set: { if !$0 { deletePrompt.entry = nil } })
    }

    private func row(_ entry: ConversationIndexEntry) -> some View {
        let current = entry.id == chat.sessionID
        return HStack(spacing: 10) {
            Button {
                Task { await chat.openConversation(entry.id) }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .font(InterfaceTypography.shared.body(14, weight: current ? 600 : 400))
                        .foregroundStyle(current ? theme.primary : theme.text)
                        .lineLimit(1)
                    Text(entry.updatedAt.formatted(date: .abbreviated, time: .shortened)
                         + " · \(entry.messageCount) сообщ.")
                        .font(InterfaceTypography.shared.body(11))
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(chat.busy)
            .accessibilityLabel("Открыть чат «\(entry.title)»")
            if current {
                Text("текущий").font(InterfaceTypography.shared.body(10))
                    .foregroundStyle(theme.primary)
            }
            Button {
                deletePrompt.entry = entry
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.secondaryText)
            .disabled(chat.busy)
            .accessibilityLabel("Удалить чат «\(entry.title)»")
        }
        .padding(10)
        .background(current ? theme.primary.opacity(0.09) : theme.background.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7)
            .stroke(current ? theme.primary.opacity(0.35) : theme.primary.opacity(0.09)))
    }
}
