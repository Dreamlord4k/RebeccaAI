import SwiftUI
import RebeccAICore

private final class MascotMenuInput: ObservableObject {
    @Published var text = ""
}

struct MascotMenuView: View {
    let openCenter: () -> Void
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @StateObject private var input = MascotMenuInput()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Меню").font(.headline)
                Text(services.stressLabel).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть меню")
            }
            if !services.stressDetails.isEmpty {
                Text(services.stressDetails).font(.caption2).foregroundStyle(.secondary)
            }
            Divider()
            if !ToolRegistry.builtins.diagnostics.isEmpty {
                Text("Некоторые функции недоступны: ошибка описания или повторяющееся имя.")
                    .font(.caption).foregroundStyle(.red)
            }
            if ToolRegistry.builtins.menuItems.isEmpty {
                Text("Быстрые функции появятся здесь на следующем этапе.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView { ToolCatalogView(forms: ToolRegistry.builtins.menuItems, services: services) }
                    .scrollIndicators(.visible)
                    .frame(minHeight: 100, maxHeight: .infinity)
            }
            if !services.status.isEmpty {
                ScrollView {
                    Text(services.status).font(.caption).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 90).scrollIndicators(.visible)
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
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: dismiss)
    }
}
