import RebeccAICore
import SwiftUI

struct ApprovalView: View {
    let request: ApprovalRequest
    let allow: () -> Void
    let cancel: () -> Void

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
        return "Происхождение: запрос пользователя через модель; в контексте данные после \(sources)."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Подтвердите действие").font(.title2.weight(.semibold))
            Text(request.preview).font(.headline).textSelection(.enabled)
            Text(origin).font(.callout).textSelection(.enabled)
            Text("Функция: \(request.name) · \(request.risk == .shell ? "команда" : "изменение")")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(arguments).font(.system(.body, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Отмена", action: cancel).keyboardShortcut(.cancelAction)
                Button("Разрешить", action: allow)
            }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 320)
        .onExitCommand(perform: cancel)
    }
}
