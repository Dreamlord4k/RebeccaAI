import SwiftUI

/// During migration both renderers share the same state and service owners.
struct ChatPanelHost: View {
    let dismiss: () -> Void
    @ObservedObject var services: ToolServices
    @ObservedObject var approvals: ApprovalCoordinator
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var windowState: ChatWindowState
    @ObservedObject var voice: VoiceChatController
    var body: some View {
        if Redesign.enabled {
            RedesignChatPanel(dismiss: dismiss, services: services, approvals: approvals,
                              chat: chat, windowState: windowState, voice: voice, openMenu: { windowState.toggleMenu?() })
        } else {
            MascotMenuView(dismiss: dismiss, services: services, approvals: approvals,
                           chat: chat, windowState: windowState, voice: voice)
        }
    }
}
