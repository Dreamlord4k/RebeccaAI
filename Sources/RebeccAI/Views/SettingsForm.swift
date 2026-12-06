import AppKit
import SwiftUI
import UniformTypeIdentifiers
import RebeccAICore

struct SettingsForm: View {
    @ObservedObject var model: SettingsViewModel
    @ObservedObject var tools: ToolServices
    let selection: ControlSection

    var body: some View {
        let typography = InterfaceTypography.shared
        let theme = InterfaceTheme(palette: tools.characterPalette)
        Group {
            if Redesign.enabled {
                ScrollView { VStack(alignment:.leading,spacing:8) { fields }.padding(.horizontal,24).padding(.bottom,16) }
                    .toggleStyle(SettingsToggleStyle())
            } else {
                Form { fields }.formStyle(.grouped).scrollContentBackground(.hidden)
            }
        }
        .font(typography.body(14))
        .foregroundStyle(theme.text)
        .buttonStyle(SettingsButtonStyle(color: theme.text))
        .tint(theme.primary)
        .textFieldStyle(.plain)
        .disabled(selection != .journal && (model.busy || model.readOnly))
        .alert("Удалить старые чаты?", isPresented: $model.retentionConfirmation) {
            Button("Удалить", role: .destructive) {
                Task { await model.confirmRetentionCleanup() }
            }
            Button("Отмена", role: .cancel) { model.retentionPreview = nil }
        } message: {
            let preview = model.retentionPreview
            Text("Будет удалено \(preview?.count ?? 0) чатов (\(SettingsViewModel.byteText(preview?.bytes ?? 0))). Это необратимо, корзины нет. Текущий открытый чат не удаляется.")
        }
    }

    @ViewBuilder private var fields:some View {
        let typography=InterfaceTypography.shared
        let theme=InterfaceTheme(palette:tools.characterPalette)

            if selection == .character { SettingsSection(title:"Персонаж") {
                HStack {
                    Text("Живость")
                    Slider(value: Binding(
                        get: { Double(model.draft.liveliness) },
                        set: { model.draft.liveliness = Int($0) }
                    ), in: 0...4, step: 1)
                    Text("\(model.draft.liveliness)").monospacedDigit()
                }
                Toggle("Интересные факты", isOn: $model.draft.ambientFacts)
                Text("Редкие проверенные факты в облачке. При живости 0 и в тихом режиме не показываются.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                Toggle("Показывать поверх полноэкранных приложений", isOn: $model.draft.showOverFullscreen)
                HStack {
                    Button("Показать пример облачка") { tools.previewPhrase?() }
                    Text("Реплика появится рядом с маскотом.")
                        .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                }
                if model.addressMigrationPending {
                    Text("Обращения пока не перенесены в память")
                    TextEditor(text: $model.userNames).frame(minHeight: 60)
                        .scrollContentBackground(.hidden).interfaceField(theme)
                    error("userNames", "Допускается до 20 обращений длиной до 80 символов.")
                }
                SettingsTextField("ID пака персонажа (необязательно)", text: $model.characterID)
                    .interfaceField(theme)
            }
            }
            if selection == .sites { SettingsSection(title:"Сайты") {
                Toggle("Искать адреса в истории браузеров", isOn: $model.browserHistoryEnabled)
                Text("Поиск по запросу в локальной истории Chrome, Firefox и Safari. Выбор адреса остаётся за вами; доступ к некоторым файлам может требовать разрешения macOS.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                Text("Адреса сайтов")
                ForEach($model.aliasEntries) { $entry in
                    HStack {
                        SettingsTextField("Название", text: $entry.name).interfaceField(theme)
                        SettingsTextField("https://адрес", text: $entry.url).interfaceField(theme)
                        Button { model.removeAlias(entry.id) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).accessibilityLabel("Удалить адрес")
                    }
                }
                Button("Добавить адрес") { model.addAlias() }
                error("siteAliases", "Проверьте названия, повторы и адреса HTTP(S).")
            }
            }
            if selection == .model { SettingsSection(title:"Локальная модель") {
                Toggle("Манера персонажа в разговоре", isOn: $model.conversationPersonaEnabled)
                HStack {
                    Button("Gemma 4 E4B") {
                        model.draft.model.name = "gemma4:e4b"
                        model.topP = "0.95"; model.topK = "64"; model.thinkingMode = .auto
                    }
                    Button("Qwen3.5 9B Q4_K_M") {
                        model.draft.model.name = "qwen3.5:9b-q4_K_M"
                        model.topP = "0.95"; model.topK = "20"; model.thinkingMode = .auto
                    }
                    Button("Qwen3 8B") {
                        model.draft.model.name = "qwen3:8b"
                        model.topP = "0.95"; model.topK = "20"; model.thinkingMode = .auto
                    }
                }
                Text("Пресеты задают имя, top_p/top_k и режим мышления; остальные настройки сохраняются.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                SettingsTextField("Имя модели", text: $model.draft.model.name).interfaceField(theme)
                error("model.name", "Укажите имя модели длиной до 100 символов.")
                SettingsTextField("Температура разговора (0–2)", text: $model.chatTemperature).interfaceField(theme)
                error("model.chatTemperature", "Введите число от 0 до 2.")
                SettingsTextField("Температура действий (0–2)", text: $model.actionTemperature).interfaceField(theme)
                error("model.actionTemperature", "Введите число от 0 до 2.")
                if Redesign.enabled { SettingsThinkingPicker(selection:$model.thinkingMode) }
                else {
                Picker("Мышление", selection: $model.thinkingMode) {
                    ForEach([ThinkingMode.auto, .never, .always], id: \.self) { mode in Text(mode.title).tag(mode) }
                }.pickerStyle(.segmented)
                }
                Text("Авто: thinking только для сложных задач; простые действия и метрики остаются быстрыми. Режим одного сообщения в чате важнее глобального.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                SettingsTextField("Контекст (2048–32768 токенов)", text: $model.contextTokens).interfaceField(theme)
                error("model.contextTokens", "Введите целое число от 2048 до 32768.")
                SettingsTextField("Выгружать после простоя, секунд (30–3600)", text: $model.idleSeconds).interfaceField(theme)
                error("model.idleSeconds", "Введите целое число от 30 до 3600.")
                SettingsTextField("Ожидание ответа Ollama, секунд (1–3600)", text: $model.requestTimeoutSeconds).interfaceField(theme)
                error("model.requestTimeoutSeconds", "Введите целое число от 1 до 3600.")
                SettingsTextField("Ожидание инструмента, секунд (1–3600)", text: $model.toolTimeoutSeconds).interfaceField(theme)
                error("model.toolTimeoutSeconds", "Введите целое число от 1 до 3600.")
                SettingsTextField("Лимит чата, токенов (1–32768)", text: $model.numPredictChat).interfaceField(theme)
                error("model.numPredictChat", "Введите целое число от 1 до 32768; по умолчанию 512.")
                SettingsTextField("Лимит действий, токенов (1–32768)", text: $model.numPredictAction).interfaceField(theme)
                error("model.numPredictAction", "Введите целое число от 1 до 32768; по умолчанию 2048.")
                HStack {
                    SettingsTextField("top_p (0–1, пусто = не задавать)", text: $model.topP).interfaceField(theme)
                    SettingsTextField("top_k (1–200, пусто = не задавать)", text: $model.topK).interfaceField(theme)
                }
                error("model.topP", "Введите число от 0 до 1 или оставьте пустым.")
                error("model.topK", "Введите целое от 1 до 200 или оставьте пустым.")
                HStack {
                    Button("Проверить Ollama") {
                        Task {
                            let status = await tools.modelStatus()
                            let capabilities = tools.modelCapabilities.map { "\n" + $0.displaySummary } ?? ""
                            model.modelMessage = statusText(status) + capabilities
                        }
                    }
                    Button("Выгрузить модель") {
                        Task {
                            do {
                                try await tools.unloadModel()
                                model.modelMessage = "Модель выгружена; активная генерация не прерывалась."
                            } catch {
                                model.modelMessage = error.localizedDescription
                            }
                        }
                    }
                }
                if !model.modelMessage.isEmpty {
                    Text(model.modelMessage).font(typography.body(13)).foregroundStyle(theme.secondaryText)
                }
            }
            }
            if selection == .quiet { SettingsSection(title:"Тихий режим") {
                Toggle("Включить тихий режим", isOn: $model.draft.quiet.enabled)
                Toggle("Не отвлекать в полноэкранных приложениях", isOn: $model.draft.quiet.fullscreen)
                Text(model.fullscreenAccess
                     ? "Доступ к определению полного экрана разрешён. Неизвестное состояние не включает тихий режим."
                     : "Проверка полного экрана недоступна без «Универсального доступа» macOS. Неизвестное состояние не включает тихий режим; явные Bundle ID ниже продолжают работать.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Запросить доступ") { FullscreenAccess.request(); model.fullscreenAccess = FullscreenAccess.isTrusted }
                    Button("Проверить доступ") { model.fullscreenAccess = FullscreenAccess.isTrusted }
                }
                Text("Bundle ID приложений — по одному на строку")
                TextEditor(text: $model.bundleIDs).frame(minHeight: 120)
                    .scrollContentBackground(.hidden).interfaceField(theme)
                error("quiet.bundleIds", "Допускается до 100 идентификаторов длиной до 200 символов.")
            }
            }
            if selection == .obsidian { SettingsSection(title:"Obsidian") {
                SettingsTextField("Абсолютный путь к хранилищу", text: $model.draft.obsidian.vaultPath).interfaceField(theme)
                error("obsidian.vaultPath", "Укажите существующую абсолютную папку или оставьте поле пустым.")
                HStack {
                    Button("Выбрать папку…") { chooseVaultFolder() }
                    Text("Путь и имя проверяются вместе.")
                        .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                }
                SettingsTextField("Имя хранилища", text: $model.draft.obsidian.vaultName).interfaceField(theme)
                error("obsidian.vaultName", "Укажите имя хранилища вместе с путём (до 200 символов).")
                SettingsTextField("Папка daily относительно хранилища", text: $model.draft.obsidian.dailyFolder).interfaceField(theme)
                error("obsidian.dailyFolder", "Укажите относительную папку без . и .. или оставьте поле пустым.")
            }
            }
            if selection == .system { SettingsSection(title:"Система") {
                Toggle("Перевод выделения по горячей клавише", isOn: $model.draft.hotkeys.enabled)
                SettingsTextField("Комбинация, например ⌥⌘T", text: $model.draft.hotkeys.clipboard)
                    .interfaceField(theme).disabled(!model.draft.hotkeys.enabled)
                Text(model.hotkeyStatus)
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                Text("Изменения применяются после сохранения. Комбинация срабатывает в другом приложении, не забирая фокус.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                error("hotkeys.clipboard", "Нужна комбинация с ⌘, ⌥ или ⌃, например ⌥⌘T.")
                Toggle("Экономить энергию на батарее", isOn: $model.draft.energy.enabled)
                Toggle("Разрешать команды чтения без подтверждения", isOn: $model.draft.allowReadOnlyShellWithoutConfirmation)
                Divider()
                Stepper("Список задач в \(model.draft.planning.morningHour):00",
                        value: $model.draft.planning.morningHour, in: 0...23)
                Stepper("Проверка задач в \(model.draft.planning.reviewHour):00",
                        value: $model.draft.planning.reviewHour, in: 0...23)
                Text("Утренний список и вечерняя проверка задач. Если приложение было закрыто, проверка появится при следующем запуске.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                error("planning.hours", "Часы должны быть от 0 до 23.")
                error("planning.order", "Утренний список должен быть раньше вечерней проверки.")
                Toggle("Звук напоминаний", isOn: $model.draft.planning.soundEnabled)
                Text("Только строго ограниченные команды ls, ps, df и mdfind; остальные требуют подтверждения.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                Divider()
                Picker("Хранить чаты", selection: $model.historyRetention) {
                    ForEach(RetentionPeriod.allCases, id: \.self) { period in
                        Text(period.title).tag(period)
                    }
                }
                .onChange(of: model.historyRetention) {
                    model.retentionPreview = nil
                    model.retentionConfirmation = false
                    model.retentionMessage = ""
                }
                Text("Удаляются только локальные чаты RebeccAI и копии приложений. Оригиналы файлов пользователя не затрагиваются. Текущий открытый чат не удаляется; удаление необратимо, корзины нет.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Смена настройки применяется при следующем запуске или по кнопке ниже; сама по себе она ничего не удаляет.")
                    .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Очистить старые данные сейчас") {
                        Task { await model.requestRetentionCleanup() }
                    }
                    .disabled(model.historyRetention == .forever)
                    if let preview = model.retentionPreview, preview.count > 0 {
                        Text("\(preview.count) чатов · \(SettingsViewModel.byteText(preview.bytes))")
                            .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                    }
                }
                if !model.retentionMessage.isEmpty {
                    Text(model.retentionMessage)
                        .font(typography.body(13)).foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            }
            if selection == .journal { SettingsSection(title:"Журнал функций") {
                if !tools.logError.isEmpty {
                    Text(tools.logError).foregroundStyle(theme.errorText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Экспорт журнала…") { exportJournal() }
                    Button("Очистить журнал") { confirmClearJournal() }
                }
                if !model.journalMessage.isEmpty {
                    Text(model.journalMessage).font(typography.body(13)).foregroundStyle(theme.secondaryText)
                }
                if !tools.registryDiagnostics.isEmpty {
                    Text("Диагностика реестра инструментов:").font(typography.body(13)).foregroundStyle(theme.warningText)
                    ForEach(Array(tools.registryDiagnostics.enumerated()), id: \.offset) { _, line in
                        Text(line).font(typography.body(13)).textSelection(.enabled)
                    }
                }
                if tools.entries.isEmpty { Text("Вызовов пока нет.").foregroundStyle(theme.secondaryText) }
                ForEach(tools.entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(entry.timestamp.formatted()) · \(entry.name)").font(typography.body(14, weight: 500))
                        Text("Аргументы: \(entry.arguments)").textSelection(.enabled)
                        Text("Результат: \(outcome(entry.outcome))").textSelection(.enabled)
                    }
                }
                Button("Обновить журнал") { Task { await tools.refresh() } }
            } }

    }

    private func statusText(_ status: HUDOllamaStatus) -> String {
        switch status {
        case .checking: "Ollama: проверка…"
        case .loaded: "Ollama онлайн, модель загружена."
        case .unloaded: "Ollama онлайн, модель выгружена."
        case .offline: "Ollama недоступна локально."
        case .unknown: "Статус Ollama неизвестен."
        }
    }

    private func exportJournal() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "rebeccai-tool-log.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await tools.exportLog(to: url)
                model.journalMessage = "Журнал экспортирован: \(url.lastPathComponent)."
            } catch {
                model.journalMessage = "Не удалось экспортировать журнал: \(error.localizedDescription)"
            }
        }
    }

    private func confirmClearJournal() {
        let alert = NSAlert()
        alert.messageText = "Очистить журнал?"
        alert.informativeText = "Все записи локального журнала будут удалены. Это действие нельзя отменить."
        alert.addButton(withTitle: "Очистить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do {
                try await tools.clearLog()
                model.journalMessage = "Журнал очищен."
            } catch {
                model.journalMessage = "Не удалось очистить журнал: \(error.localizedDescription)"
            }
        }
    }

    private func chooseVaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        if panel.runModal() == .OK, let url = panel.url {
            model.draft.obsidian.vaultPath = url.path
            if model.draft.obsidian.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                model.draft.obsidian.vaultName = url.lastPathComponent
            }
        }
    }

    @ViewBuilder private func error(_ field: String, _ text: String) -> some View {
        if model.errors.contains(field) {
            Text(text).font(InterfaceTypography.shared.body(13))
                .foregroundStyle(InterfaceTheme(palette: tools.characterPalette).errorText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func outcome(_ value: String) -> String {
        if value == "pending" { return "Ожидает завершения" }
        if value.hasPrefix("needs_selection: ") { return "Требуется выбор: " + value.dropFirst("needs_selection: ".count) }
        if value.hasPrefix("success: ") { return "Успешно: " + value.dropFirst("success: ".count) }
        if value.hasPrefix("error: ") { return "Ошибка: " + value.dropFirst("error: ".count) }
        return value
    }
}
