import RebeccAICore
import SwiftUI

private final class ToolFormState: ObservableObject {
    @Published var values: [String: String] = [:]
    @Published var toggles: [String: Bool] = [:]
}

struct ToolCatalogView: View {
    let forms: [ToolFormDescriptor]

    var body: some View {
        ForEach(forms, id: \.name) { form in ToolFormView(form: form) }
    }
}

private struct ToolFormView: View {
    let form: ToolFormDescriptor
    @StateObject private var state = ToolFormState()

    var body: some View {
        DisclosureGroup(form.title) {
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
                Button("Выполнить") {}.disabled(true)
            }
            .padding(.vertical, 6)
        }
    }
}
