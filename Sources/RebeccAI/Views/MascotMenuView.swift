import SwiftUI

private final class MascotMenuInput: ObservableObject {
    @Published var text = ""
}

struct MascotMenuView: View {
    let openCenter: () -> Void
    let dismiss: () -> Void
    @StateObject private var input = MascotMenuInput()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Меню").font(.headline)
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть меню")
            }
            Divider()
            Text("Быстрые функции появятся здесь на следующем этапе.")
                .foregroundStyle(.secondary)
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
