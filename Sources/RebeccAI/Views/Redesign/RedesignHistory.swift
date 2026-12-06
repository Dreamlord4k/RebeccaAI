import RebeccAICore
import SwiftUI

@MainActor
final class HistoryPresentation: ObservableObject {
    @Published var query = ""
    @Published var deleting: ConversationIndexEntry?
}

struct RedesignHistory: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var state: HistoryPresentation
    var interactive = true
    private var t: DesignTokens { .current }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Button { if interactive { chat.newChat() } } label: {
                Label("Новый",systemImage:"plus").frame(maxWidth:.infinity)
            }.buttonStyle(TokenButtonStyle()).disabled(chat.busy)
                .keyboardShortcut("n",modifiers:.command)
            TextField("Поиск по чатам",text:$state.query).textFieldStyle(.plain)
                .font(InterfaceTypography.shared.body(12)).padding(8)
                .overlay(Rectangle().stroke(t.color("color.line.strong"),lineWidth:1))
                .accessibilityLabel("Поиск по названию чата")
            ScrollView {
                LazyVStack(alignment:.leading,spacing:4) {
                    if filtered.isEmpty {
                        Text(state.query.isEmpty ? "Сохранённых чатов пока нет." : "Чаты не найдены.")
                            .font(InterfaceTypography.shared.body(12)).padding(.top,10)
                    }
                    ForEach(filtered) { entry in
                        Button { if interactive { Task { await chat.openConversation(entry.id) } } } label: {
                            VStack(alignment:.leading,spacing:4) {
                                Text(entry.title).font(InterfaceTypography.shared.body(12,weight:600)).lineLimit(2)
                                Text("\(entry.updatedAt.formatted(date:.abbreviated,time:.shortened)) / \(entry.messageCount) сообщ.")
                                    .font(InterfaceTypography.shared.mono(10)).foregroundStyle(t.color("color.text.secondary"))
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(8).contentShape(Rectangle()).modifier(TokenFocusOutline())
                                .background(entry.id == chat.sessionID ? t.color("color.accent.teal").opacity(0.08) : .clear)
                                .overlay(Rectangle().stroke(entry.id == chat.sessionID ? t.color("color.accent.teal-line") : .clear,lineWidth:1))
                        }.buttonStyle(.plain).disabled(chat.busy)
                            .accessibilityLabel("Открыть чат «\(entry.title)»")
                            .accessibilityValue(entry.id == chat.sessionID ? "Текущий" : "")
                            .contextMenu { Button("Удалить чат",role:.destructive) { state.deleting = entry }.disabled(chat.busy || !interactive) }
                            .accessibilityAction(named:Text("Удалить чат")) { if interactive && !chat.busy { state.deleting = entry } }
                    }
                }
            }
            if let error=chat.conversationError { Text(error).font(InterfaceTypography.shared.body(11)).foregroundStyle(t.color("color.accent.coral")).textSelection(.enabled) }
        }.padding(12).background(t.color("color.surface.sidebar"))
            .foregroundStyle(t.color("color.text.primary"))
            .task { if interactive { await chat.refreshConversationList() } }
            .alert("Удалить чат?",isPresented:Binding(get:{state.deleting != nil},set:{ if !$0 { state.deleting=nil } })) {
                Button("Удалить",role:.destructive) { if let entry=state.deleting,interactive { Task { await chat.deleteConversation(entry.id) } }; state.deleting=nil }
                Button("Отмена",role:.cancel) { state.deleting=nil }
            } message: { Text("«\(state.deleting?.title ?? "")» будет удалён без возможности восстановления.") }
    }
    private var filtered:[ConversationIndexEntry] {
        let query=state.query.trimmingCharacters(in:.whitespacesAndNewlines)
        return chat.conversations.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
    }
}
