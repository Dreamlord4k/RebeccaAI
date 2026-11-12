import RebeccAICore
import SwiftUI

private final class ReminderDeletePrompt: ObservableObject {
    @Published var item: ReminderItem?
}

struct ReminderListView: View {
    @ObservedObject var tools: ToolServices
    let theme: InterfaceTheme
    @StateObject private var model: ReminderListModel
    @StateObject private var deletePrompt = ReminderDeletePrompt()

    init(tools: ToolServices, theme: InterfaceTheme) {
        self.tools = tools
        self.theme = theme
        _model = StateObject(wrappedValue: ReminderListModel(service: tools.reminders))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Напоминания").font(InterfaceTypography.shared.header(18))
                    Text("Дедлайны хранятся локально; выполненное и просроченное остаётся в архиве.")
                        .font(InterfaceTypography.shared.body(12))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button("Обновить") { Task { await model.load() } }
                    .buttonStyle(InterfaceButtonStyle(color: theme.secondary, enabled: !model.busy))
                    .disabled(model.busy)
            }
            Picker("Область", selection: $model.scope) {
                Text("Ближайшие").tag(ReminderListScope.upcoming)
                Text("Архив").tag(ReminderListScope.archive)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Ближайшие или архив")
            Text(model.rangeText)
                .font(InterfaceTypography.shared.body(11))
                .foregroundStyle(theme.secondaryText)
            if !model.error.isEmpty {
                Text(model.error).font(InterfaceTypography.shared.body(12))
                    .foregroundStyle(theme.danger).textSelection(.enabled)
            }
            if model.visible.isEmpty {
                Text(model.busy ? "Загружаю напоминания…" : "Здесь пока ничего нет.")
                    .font(InterfaceTypography.shared.body(13))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(model.visible) { item in
                            row(item)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .reminderStoreChanged)) { _ in
            Task { await model.load() }
        }
        .alert("Удалить из архива?", isPresented: deletePresented) {
            Button("Удалить", role: .destructive) {
                guard let item = deletePrompt.item else { return }
                deletePrompt.item = nil
                Task { await model.delete(item) }
            }
            Button("Отмена", role: .cancel) { deletePrompt.item = nil }
        } message: {
            Text("«\(deletePrompt.item?.title ?? "")» будет удалено без возможности восстановления.")
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(get: { deletePrompt.item != nil },
                set: { if !$0 { deletePrompt.item = nil } })
    }

    private func row(_ item: ReminderItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(InterfaceTypography.shared.body(14, weight: item.status == .overdue ? 600 : 400))
                        .foregroundStyle(item.status == .overdue ? theme.danger : theme.text)
                        .lineLimit(1)
                    Text(statusLabel(item.status))
                        .font(InterfaceTypography.shared.body(10))
                        .foregroundStyle(item.status == .overdue ? theme.danger : theme.secondaryText)
                }
                Text(dueLabel(item))
                    .font(InterfaceTypography.shared.body(11))
                    .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            if item.status == .active || item.status == .overdue {
                Button("Готово") { Task { await model.complete(item) } }
                    .buttonStyle(.plain)
                    .font(InterfaceTypography.shared.body(11, weight: 500))
                    .foregroundStyle(theme.primary)
                    .disabled(model.busy)
                    .accessibilityLabel("Отметить «\(item.title)» выполненным")
                Button("Отменить") { Task { await model.cancel(item) } }
                    .buttonStyle(.plain)
                    .font(InterfaceTypography.shared.body(11))
                    .foregroundStyle(theme.secondaryText)
                    .disabled(model.busy)
                    .accessibilityLabel("Отменить напоминание «\(item.title)»")
            }
            if model.scope == .archive {
                Button {
                    deletePrompt.item = item
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.secondaryText)
                .disabled(model.busy)
                .accessibilityLabel("Удалить «\(item.title)» из архива")
            }
        }
        .padding(.vertical, 10)
        .overlay(Rectangle().fill(theme.primary.opacity(0.12)).frame(height: 1), alignment: .bottom)
    }

    private func statusLabel(_ status: ReminderStatus) -> String {
        switch status {
        case .active: "активно"
        case .overdue: "просрочено"
        case .completed: "выполнено"
        case .cancelled: "отменено"
        }
    }

    private func dueLabel(_ item: ReminderItem) -> String {
        let zone = TimeZone(identifier: item.timeZoneID) ?? .current
        let value: String
        if item.isAllDay, let date = item.allDayDate {
            value = date
        } else {
            value = ReminderDate.localDateTime(item.dueAt, timeZone: zone)
        }
        return "\(value) · \(item.timeZoneID) · \(item.kind == .event ? "встреча" : "задача")"
    }
}
