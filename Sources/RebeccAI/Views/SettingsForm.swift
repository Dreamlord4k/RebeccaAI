import SwiftUI

struct SettingsForm: View {
    @ObservedObject var model: SettingsViewModel

    var body: some View {
        Form {
            Section("Персонаж") {
                HStack {
                    Text("Живость")
                    Slider(value: Binding(
                        get: { Double(model.draft.liveliness) },
                        set: { model.draft.liveliness = Int($0) }
                    ), in: 0...4, step: 1)
                    Text("\(model.draft.liveliness)").monospacedDigit()
                }
                Toggle("Показывать поверх полноэкранных приложений", isOn: $model.draft.showOverFullscreen)
                TextField("ID пака персонажа (необязательно)", text: $model.characterID)
                Toggle("Генерировать реплики моделью", isOn: $model.draft.generatedPhrases)
            }
            Section("Локальная модель") {
                TextField("Имя модели", text: $model.draft.model.name)
                error("model.name", "Укажите имя модели длиной до 100 символов.")
                TextField("Температура (0–2)", text: $model.temperature)
                error("model.temperature", "Введите число от 0 до 2.")
                TextField("Контекст (2048–32768 токенов)", text: $model.contextTokens)
                error("model.contextTokens", "Введите целое число от 2048 до 32768.")
                TextField("Выгружать после простоя, секунд (30–3600)", text: $model.idleSeconds)
                error("model.idleSeconds", "Введите целое число от 30 до 3600.")
            }
            Section("Тихий режим") {
                Toggle("Включить тихий режим", isOn: $model.draft.quiet.enabled)
                Toggle("Не отвлекать в полноэкранных приложениях", isOn: $model.draft.quiet.fullscreen)
                Text("Bundle ID приложений — по одному на строку")
                TextEditor(text: $model.bundleIDs).frame(minHeight: 120)
                error("quiet.bundleIds", "Допускается до 100 идентификаторов длиной до 200 символов.")
            }
            Section("Obsidian") {
                TextField("Абсолютный путь к хранилищу", text: $model.draft.obsidian.vaultPath)
                error("obsidian.vaultPath", "Укажите абсолютный путь или оставьте поле пустым.")
                TextField("Имя хранилища", text: $model.draft.obsidian.vaultName)
                error("obsidian.vaultName", "Имя не должно превышать 200 символов.")
            }
            Section("Система") {
                TextField("Горячая клавиша буфера", text: $model.draft.hotkeys.clipboard)
                error("hotkeys.clipboard", "Укажите сочетание длиной до 100 символов.")
                Toggle("Экономить энергию на батарее", isOn: $model.draft.energy.enabled)
                Toggle("Разрешать команды чтения без подтверждения", isOn: $model.draft.allowReadOnlyShellWithoutConfirmation)
                    .disabled(true)
                Text("Исключение для команд чтения пока не согласовано и отключено.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .disabled(model.busy || model.readOnly)
    }

    @ViewBuilder private func error(_ field: String, _ text: String) -> some View {
        if model.errors.contains(field) { Text(text).font(.caption).foregroundStyle(.red) }
    }
}
