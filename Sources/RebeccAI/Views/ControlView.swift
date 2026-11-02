import SwiftUI

struct ControlView: View {
    @ObservedObject var model: SettingsViewModel
    @ObservedObject var tools: ToolServices

    var body: some View {
        let theme = InterfaceTheme(palette: tools.characterPalette)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "sparkle").foregroundStyle(theme.stressAccent(tools.stressLevel))
                Text("RebeccAI").font(.title2.weight(.semibold))
                Spacer()
                Text("Центр управления").foregroundStyle(.secondary)
            }
            .padding(20)
            .background(theme.background.opacity(0.96))
            Divider()
            SettingsForm(model: model, tools: tools)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                if !model.message.isEmpty {
                    Text(model.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                HStack {
                    Text("Некоторые функции появятся на следующих этапах.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if model.readOnly {
                        Button("Загрузить заново") { Task { await model.load() } }
                    }
                    Button("Отмена") { model.reset(); model.message = "Изменения отменены." }
                        .disabled(model.busy || model.readOnly)
                    Button("Сохранить") { Task { await model.save() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.busy || model.readOnly)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 660, minHeight: 480)
    }
}
