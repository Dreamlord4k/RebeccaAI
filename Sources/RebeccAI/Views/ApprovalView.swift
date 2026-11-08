import RebeccAICore
import SwiftUI

struct ApprovalView: View {
    let request: ApprovalRequest
    let allow: () -> Void
    let cancel: () -> Void
    var compact = false
    var theme: InterfaceTheme? = nil

    private var arguments: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(ToolValue.object(request.arguments)) else { return "Не удалось показать аргументы." }
        return String(decoding: data, as: UTF8.self)
    }

    private var origin: String {
        guard request.source == .llm else { return "Происхождение: ручной запрос пользователя." }
        guard !request.resultOrigins.isEmpty else { return "Происхождение: запрос пользователя через модель." }
        let sources = request.resultOrigins.map { item in
            let target = item.target.map { " \($0.debugDescription)" } ?? ""
            return item.tool == "read_text" ? "чтения файла\(target)" : "результата \(item.tool)\(target)"
        }.joined(separator: ", ")
        return "Происхождение: запрос пользователя; в контексте данные после \(sources)."
    }

    var body: some View {
        let colors = theme ?? InterfaceTheme(palette: nil)
        let typography = InterfaceTypography.shared
        VStack(alignment: .leading, spacing: compact ? 6 : 14) {
            Text("Подтвердите действие").font(typography.header(compact ? 16 : 18))
            if compact {
                ScrollView {
                    Text(compactPreview).font(typography.body(13)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                }.frame(height: 40)
            } else {
                Text(request.preview).font(typography.body(16)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if request.risk == .shell, case let .string(explanation)? = request.arguments["explanation"] {
                ScrollView {
                    Text("Объяснение: \(explanation)").font(typography.body(14)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: compact ? 36 : 64)
            }
            if request.name != "memory_clear" {
                ScrollView {
                    Text(origin).font(typography.body(13)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                }.frame(height: compact ? 50 : 64)
                Text("Функция: \(request.name) · \(request.risk == .shell ? "команда" : "изменение")")
                    .font(typography.body(13)).foregroundStyle(colors.secondaryText)
                ScrollView {
                    Text(arguments).font(typography.body(13))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10).background(.quaternary, in: CutCornerShape(cut: 6))
            } else { Spacer(minLength: 0) }
            HStack {
                Spacer()
                Button("Отмена", action: cancel).buttonStyle(InterfaceButtonStyle(color: colors.primary))
                    .keyboardShortcut(.cancelAction)
                Button(request.name == "memory_clear" ? "Очистить память" : "Разрешить", action: allow)
                    .buttonStyle(InterfaceButtonStyle(color: colors.secondary))
            }
        }
        .padding(compact ? 10 : 20)
        .frame(minWidth: compact ? 0 : 460, minHeight: compact ? 0 : 320)
        .background(colors.background)
        .foregroundStyle(colors.text)
        .tint(colors.primary)
        .preferredColorScheme(.dark)
        .onExitCommand(perform: cancel)
    }

    private var compactPreview: String {
        if request.risk == .shell, case let .string(command)? = request.arguments["command"] {
            return "Команда: \(command)"
        }
        return request.preview
    }
}
