import SwiftUI
import RebeccAICore

struct MemoryManagementView: View {
    @StateObject private var model: MemoryManagementModel
    @ObservedObject var tools: ToolServices

    init(tools: ToolServices) {
        self.tools = tools
        _model = StateObject(wrappedValue: MemoryManagementModel(tools: tools))
    }

    var body: some View {
        let theme = InterfaceTheme(palette: tools.characterPalette)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !Redesign.enabled { Text("Память").font(InterfaceTypography.shared.header(16)).foregroundStyle(theme.primary) }
                Toggle("Использовать в ответах", isOn: Binding(get: { model.enabled }, set: { value in
                    Task { await model.perform(.setEnabled(value, revision: model.revision)) }
                })).disabled(model.busy || !model.hasLoaded)
                Text("Выключение не удаляет записи. Новый чат сохраняет их.")
                    .foregroundStyle(theme.secondaryText)
                if !model.error.isEmpty {
                    Text(model.error).foregroundStyle(theme.errorText).textSelection(.enabled)
                    Button("Повторить") { Task { await model.load() } }
                        .buttonStyle(InterfaceButtonStyle(color: theme.primary)).disabled(model.busy)
                } else if model.entries.isEmpty {
                    Text(model.busy ? "Загружаю память…" : "Сохранённых записей пока нет.")
                        .foregroundStyle(theme.secondaryText)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.entries) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(label(entry)).font(InterfaceTypography.shared.body(12)).foregroundStyle(theme.secondaryText)
                                if model.editing == entry.id {
                                    TextEditor(text: $model.draft).frame(minHeight: 66).scrollContentBackground(.hidden).interfaceField(theme).accessibilityLabel("Текст записи")
                                    HStack {
                                        Button("Отмена") { model.editing = nil }
                                        Button("Сохранить") {
                                            Task { await model.perform(.editRecord(id: entry.id, revision: entry.revision, text: model.draft, scope: entry.scope)); if model.error.isEmpty { model.editing = nil } }
                                        }.disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy || !model.hasLoaded)
                                    }
                                } else {
                                    Text(entry.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    HStack {
                                        Button("Изменить") { model.editing = entry.id; model.draft = entry.text }
                                        Button("Забыть") { Task { await model.perform(.forgetRecord(id: entry.id, revision: entry.revision)) } }
                                    }.disabled(model.busy || !model.hasLoaded)
                                }
                            }.padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                            Divider()
                        }
                    }
                    Button("Очистить память") { Task { await model.perform(.clear) } }
                        .buttonStyle(InterfaceButtonStyle(color: theme.secondary)).disabled(model.busy || !model.hasLoaded)
                }
                if !model.notice.isEmpty { Text(model.notice).foregroundStyle(theme.secondaryText).fixedSize(horizontal: false, vertical: true) }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .buttonStyle(InterfaceButtonStyle(color: theme.text))
        }.task { await model.load() }
    }

    private func label(_ entry: MemoryManagementEntry) -> String {
        let kind = switch entry.kind { case "address": "Обращение"; case "preference": "Предпочтение"; default: "Факт" }
        if case let .topic(topic) = entry.scope { return "\(kind) · \(topic)" }
        return kind
    }
}
