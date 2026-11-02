import SwiftUI
import RebeccAICore

struct MascotMenuView: View {
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @ObservedObject var chat: ChatViewModel

    var body: some View {
        let theme = InterfaceTheme(palette: services.characterPalette)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Чат").font(.headline)
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть чат")
            }
            if let announcement = chat.announcement {
                ScrollView {
                    Text(announcement).font(.callout).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 120)
            }
            if !services.status.isEmpty && chat.applicationChoice == nil && chat.websiteChoice == nil {
                ScrollView {
                    Text(services.status).font(.caption).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 70).scrollIndicators(.visible)
            }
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
                }.frame(maxHeight: .infinity)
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
        .background(theme.background.opacity(0.97), in: CutCornerShape())
        .overlay(CutCornerShape().stroke(theme.stressAccent(services.stressLevel).opacity(0.7), lineWidth: 1))
        .foregroundStyle(.white)
        .onExitCommand(perform: dismiss)
    }

}
