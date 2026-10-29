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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Подтвердите действие").font(.title2.weight(.semibold))
            Text(request.preview).font(.headline).textSelection(.enabled)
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
