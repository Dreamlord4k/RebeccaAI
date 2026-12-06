import SwiftUI

struct ControlView: View {
    @ObservedObject var model: SettingsViewModel
    @ObservedObject var tools: ToolServices
    var chat: ChatViewModel?
    var close:()->Void
    var minimize:()->Void
    @StateObject private var navigation = ControlNavigation()

    init(model:SettingsViewModel,tools:ToolServices,chat:ChatViewModel? = nil,navigation:ControlNavigation? = nil,close:@escaping ()->Void = {},minimize:@escaping ()->Void = {}) {
        self.model=model; self.tools=tools; self.chat=chat; self.close=close; self.minimize=minimize
        _navigation=StateObject(wrappedValue:navigation ?? ControlNavigation())
    }
    var body:some View {
        RedesignControlView(model:model,tools:tools,chat:chat,navigation:navigation,close:close,minimize:minimize)
    }
}
