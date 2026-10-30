import SwiftUI
import RebeccAICore

private final class MascotMenuInput: ObservableObject {
    @Published var text = ""
    @Published var showTools = false
}

struct MascotMenuView: View {
    let openCenter: () -> Void
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @StateObject private var input = MascotMenuInput()
    @ObservedObject var metrics: MenuMetricsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Система").font(.headline)
                Spacer()
                Text(services.stressLabel).font(.caption2).foregroundStyle(.secondary)
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть меню")
            }
            VStack(alignment: .leading, spacing: 6) {
                metric("CPU", metrics.cpu)
                metric("Оперативная память", metrics.memory)
                metric("Тепловое состояние", metrics.thermal)
                    .help("Общее тепловое состояние системы, не температура процессора в градусах.")
                metric("Диск", metrics.disk)
                metric("Входящий трафик", metrics.incoming)
                metric("Исходящий трафик", metrics.outgoing)
            }
            Text("Скорость текущего трафика, не скорость тарифа")
                .font(.caption2).foregroundStyle(.secondary)
            Divider()
            Button { input.showTools.toggle() } label: {
                HStack {
                    Image(systemName: input.showTools ? "chevron.down" : "chevron.right")
                    Text("Функции")
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if input.showTools {
                if !ToolRegistry.builtins.diagnostics.isEmpty {
                    Text("Некоторые функции недоступны: ошибка описания или повторяющееся имя.")
                        .font(.caption).foregroundStyle(.red)
                }
                ScrollView { ToolCatalogView(forms: ToolRegistry.builtins.menuItems, services: services) }
                    .scrollIndicators(.visible)
                    .frame(minHeight: 65, maxHeight: .infinity)
            }
            if !services.status.isEmpty {
                ScrollView {
                    Text(services.status).font(.caption).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 70).scrollIndicators(.visible)
            }
            Button("Открыть центр управления", action: openCenter)
            Spacer(minLength: 0)
            TextField("Напишите сообщение", text: $input.text)
                .textFieldStyle(.roundedBorder)
            HStack {
                Text("Чат появится после подключения модели.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Отправить") {}.disabled(true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: dismiss)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.system(size: 12))
    }
}
