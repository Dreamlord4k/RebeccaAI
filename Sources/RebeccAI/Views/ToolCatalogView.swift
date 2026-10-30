import RebeccAICore
import SwiftUI

private final class ToolFormState: ObservableObject {
    @Published var values: [String: String] = [:]
    @Published var toggles: [String: Bool] = [:]
    @Published var expanded = false
}

struct ToolCatalogView: View {
    let forms: [ToolFormDescriptor]
    @ObservedObject var services: ToolServices

    var body: some View {
        ForEach(forms.filter { $0.name != "open_app" }, id: \.name) { form in ToolFormView(form: form, services: services) }
    }
}

private struct ToolFormView: View {
    let form: ToolFormDescriptor
    @ObservedObject var services: ToolServices
    @StateObject private var state = ToolFormState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { state.expanded.toggle() } label: {
                HStack {
                    Image(systemName: state.expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                    Text(form.title)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(state.expanded ? "Развёрнуто" : "Свёрнуто")
            if state.expanded {
                VStack(alignment: .leading, spacing: 8) {
                ForEach(form.fields, id: \.name) { field in
                    if field.type == .boolean {
                        Toggle(field.label, isOn: Binding(
                            get: { state.toggles[field.name] ?? false },
                            set: { state.toggles[field.name] = $0 }
                        ))
                    } else {
                        TextField(field.label, text: Binding(
                            get: { state.values[field.name] ?? "" },
                            set: { state.values[field.name] = $0 }
                        ))
                    }
                }
                Button("Выполнить") {
                    guard let arguments = arguments() else { services.status = "Проверьте значения полей."; return }
                    services.start(name: form.name, arguments: arguments)
                }.disabled(services.busy)
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func arguments() -> [String: ToolValue]? {
        var result: [String: ToolValue] = [:]
        for field in form.fields {
            if field.type == .boolean {
                result[field.name] = .boolean(state.toggles[field.name] ?? false)
                continue
            }
            let value = state.values[field.name] ?? ""
            if value.isEmpty && !field.required { continue }
            switch field.type {
            case .string: result[field.name] = .string(value)
            case .integer: guard let number = Int(value) else { return nil }; result[field.name] = .integer(number)
            case .number: guard let number = Double(value.replacingOccurrences(of: ",", with: ".")), number.isFinite else { return nil }; result[field.name] = .number(number)
            case .boolean: break
            }
        }
        return result
    }
}
