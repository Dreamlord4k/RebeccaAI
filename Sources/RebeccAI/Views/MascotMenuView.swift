import SwiftUI
import RebeccAICore

private final class MascotMenuInput: ObservableObject {
    @Published var showTools = false
}

struct MascotMenuView: View {
    let openCenter: () -> Void
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @StateObject private var input = MascotMenuInput()
    @ObservedObject var metrics: MenuMetricsModel
    @ObservedObject var chat: ChatViewModel

    var body: some View {
        let theme = InterfaceTheme(palette: services.characterPalette)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Система").font(.headline)
                Spacer()
                Text(services.stressLabel).font(.caption2).foregroundStyle(.secondary)
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть меню")
            }
            InterfaceCard(theme: theme) {
                VStack(alignment: .leading, spacing: 6) {
                    metric("CPU", metrics.cpu)
                    metric("Оперативная память", metrics.memory)
                    metric("Диск", metrics.disk)
                    metric("Тепловое состояние", metrics.thermal)
                        .help("Общее тепловое состояние системы, не температура процессора в градусах.")
                    metric("Входящий трафик", metrics.incoming)
                    metric("Исходящий трафик", metrics.outgoing)
                }.foregroundStyle(theme.telemetry)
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
            if input.showTools && chat.applicationChoice == nil && chat.websiteChoice == nil {
                if !ToolRegistry.builtins.diagnostics.isEmpty {
                    Text("Некоторые функции недоступны: ошибка описания или повторяющееся имя.")
                        .font(.caption).foregroundStyle(.red)
                }
                ScrollView { ToolCatalogView(forms: ToolRegistry.builtins.menuItems, services: services) }
                    .scrollIndicators(.visible)
                    .frame(height: 75)
            }
            if !services.status.isEmpty && chat.applicationChoice == nil && chat.websiteChoice == nil {
                ScrollView {
                    Text(services.status).font(.caption).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 70).scrollIndicators(.visible)
            }
            Button("Открыть центр управления", action: openCenter)
            if !chat.lines.isEmpty && chat.applicationChoice == nil && chat.websiteChoice == nil {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(chat.lines) { line in
                                Text("\(line.role): \(line.text)").font(.caption).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading).id(line.id)
                            }
                        }
                    }.scrollIndicators(.visible)
                    .onChange(of: chat.lines.count) { _ in
                        if let last = chat.lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }.frame(height: 65)
            } else if chat.applicationChoice == nil && chat.websiteChoice == nil { Spacer(minLength: 0) }
            if chat.intentChoice {
                HStack {
                    Button("Поговорить") { chat.send(intent: .conversation) }
                    Button("Выполнить") { chat.send(intent: .action) }
                    Button("Отмена") { chat.cancelIntent() }
                }
            }
            if let choice = chat.websiteChoice {
                VStack(alignment: .leading) {
                    if !choice.candidates.isEmpty {
                        ScrollView {
                            ForEach(choice.candidates) { candidate in
                                Button("\(candidate.label) — \(candidate.address)") { chat.chooseWebsite(candidate) }
                            }
                        }.frame(maxHeight: 100)
                    }
                    TextField("https://адрес сайта", text: $chat.websiteAddress)
                    Toggle("Запомнить адрес", isOn: $chat.rememberWebsite)
                    HStack {
                        Button("Открыть") { chat.submitWebsite() }
                        Button("Отмена") { chat.cancelWebsite() }
                    }
                }
            }
            if let choice = chat.applicationChoice {
                VStack(alignment: .leading) {
                    ScrollView {
                        ForEach(choice.candidates) { candidate in
                            Button("\(candidate.label) — \(candidate.address)") { chat.chooseApplication(candidate) }
                        }
                    }.frame(height: min(CGFloat(choice.candidates.count) * 30, 90))
                        .layoutPriority(1)
                    Button("Отмена") { chat.cancelChoice() }
                }
            }
            if !chat.message.isEmpty {
                Text(chat.message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                TextField("Напишите сообщение", text: $chat.input)
                    .textFieldStyle(.roundedBorder).onSubmit { chat.send() }
                if chat.busy { Button("Стоп") { chat.cancel() } }
                else { Button("Отправить") { chat.send() }.disabled(chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: dismiss)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.system(size: 12))
    }
}
