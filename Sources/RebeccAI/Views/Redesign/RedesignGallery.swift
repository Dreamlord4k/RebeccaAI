import AppKit
import RebeccAICore
import SwiftUI

struct RedesignFixtureView: View {
    @ObservedObject var model: RedesignGalleryModel
    var body: some View {
        Group {
            if model.fixture == .genericMarks {
                ComponentGallery(packRoot:nil)
            } else if model.fixture == .components {
                ComponentGallery(packRoot: model.services.characterAssetsURL)
            } else if [.thought,.formats,.approval,.approvalLong,.reminder].contains(model.fixture) {
                RedesignSupplementalFixture(fixture:model.fixture,markRoot:model.services.characterAssetsURL)
                    .allowsHitTesting(false)
            } else if model.fixture.controlSection != nil {
                RedesignControlView(model:model.settings,tools:model.services,chat:model.chat,navigation:model.navigation,close:{},minimize:{},interactive:false)
                    .allowsHitTesting(false)
            } else if model.fixture == .menu {
                RedesignMenuPanel(services:model.services,chat:model.chat,windows:model.windowState,memory:model.memory,close:{},openSection:{_ in},interactive:false)
            } else if [.telemetry,.telemetryHot,.telemetryUnknown].contains(model.fixture) {
                RedesignTelemetry(services:model.services,metrics:model.metrics,close:{},openCenter:{},interactive:false)
            } else {
                RedesignChatPanel(dismiss: {}, services: model.services, approvals: model.services.approvals,
                    chat: model.chat, windowState: model.windowState, voice: model.voice, interactive: false,voicePreview:voicePreview)
                    .overlay(alignment: .bottom) {
                        if model.fixture == .mode {
                            HStack { ThinkingModePopover(chat: model.chat, close: {}); Spacer() }
                                .padding(.leading, 14).padding(.bottom, 114)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }.frame(width: model.fixture.size.width, height: model.fixture.size.height)
    }
    private var voicePreview:AnyView? {
        if [.recording,.voiceLocked,.voiceReduced,.voiceLong].contains(model.fixture) {
            return AnyView(VoiceOverlayContent(title:"ЗАПИСЬ",elapsed:"0:02",level:0.6,
                locked:model.fixture == .voiceLocked || model.fixture == .voiceLong,
                reduceMotion:model.fixture == .voiceReduced ? true : nil,
                stop:model.fixture == .voiceLocked || model.fixture == .voiceLong ? {} : nil,cancel:{}))
        }
        if model.fixture == .transcribing { return AnyView(VoiceOverlayContent(title:"РАСШИФРОВКА",cancel:{})) }
        return nil
    }

}

struct RedesignGallery: View {
    @StateObject private var model = RedesignGalleryModel()
    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ФИКСТУРЫ / V8").font(InterfaceTypography.shared.mono(12))
                    ForEach(RedesignFixture.allCases) { fixture in
                        Button(fixture.rawValue) { model.apply(fixture) }.buttonStyle(TokenButtonStyle())
                    }
                }
            }.frame(width: 170)
            ScrollView([.horizontal, .vertical]) { RedesignFixtureView(model: model).padding(10) }
        }.padding(16).background(DesignTokens.current.color("color.surface.case"))
    }
}
