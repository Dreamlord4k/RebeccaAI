import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class SpeechBubbleModel: ObservableObject {
    @Published var markRoot:URL?
    @Published var title = ""
    @Published var text = ""
    @Published var detail = ""
    @Published var busy = false
    @Published var isTranslation = false
    @Published var canOpen = true
    @Published var actions: [SpeechBubbleAction] = []
}

private struct SpeechBubbleView: View {
    @ObservedObject var model: SpeechBubbleModel
    let theme: InterfaceTheme
    let open: () -> Void
    let action: (SpeechBubbleAction) -> Void

    var body: some View {
        Group {
            if model.actions.isEmpty {
                Button(action: open) { content }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accessibilityLabel)
            } else {
                content
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !model.title.isEmpty {
                HStack(spacing: 6) {
                    Text(model.title)
                        .font(InterfaceTypography.shared.body(11))
                        .foregroundStyle(theme.primary)
                    if model.busy { ProgressView().controlSize(.small).tint(theme.primary) }
                    Spacer(minLength: 0)
                }
            }
            Text(model.text.isEmpty ? " " : model.text)
                .font(InterfaceTypography.shared.body(14))
                .foregroundStyle(.white)
                .lineLimit(model.isTranslation ? 5 : 4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { if model.canOpen { open() } }
            if !model.detail.isEmpty {
                Text(model.detail)
                    .font(InterfaceTypography.shared.body(11))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(2)
                    .contentShape(Rectangle())
                    .onTapGesture { if model.canOpen { open() } }
            }
            if !model.actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(model.actions, id: \.rawValue) { item in
                        Button(item.title) { action(item) }
                            .buttonStyle(.plain)
                            .font(InterfaceTypography.shared.body(12, weight: 500))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(theme.primary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.primary.opacity(0.45), lineWidth: 1))
                            .accessibilityLabel(item.title)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(theme.background, in: CutCornerShape())
        .overlay(CutCornerShape().stroke(theme.primary.opacity(0.7), lineWidth: 1))
    }

    private var accessibilityLabel: String {
        if model.isTranslation {
            let content = String(model.text.prefix(240))
            return "Перевод: \(content). \(model.detail)"
        }
        return "Открыть реплику в чате"
    }
}

struct SpeechBubbleHost:View {
    @ObservedObject var model:SpeechBubbleModel
    let theme:InterfaceTheme
    let open:()->Void
    let action:(SpeechBubbleAction)->Void
    var body:some View {
        if Redesign.enabled { RedesignThoughtBubble(model:model,open:open,action:action) }
        else { SpeechBubbleView(model:model,theme:theme,open:open,action:action) }
    }
}
