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

struct SpeechBubbleHost:View {
    @ObservedObject var model:SpeechBubbleModel
    let theme:InterfaceTheme
    let open:()->Void
    let action:(SpeechBubbleAction)->Void
    var body:some View {
        RedesignThoughtBubble(model:model,open:open,action:action)
    }
}
