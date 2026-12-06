import AppKit
import SwiftUI

@MainActor
enum RedesignControlWindow {
    static func make(model:SettingsViewModel,tools:ToolServices,chat:ChatViewModel,navigation:ControlNavigation)->NSWindow {
        let preferred=DesignTokens.current.size("windows.controlCenter.size")
        let area=NSScreen.main?.visibleFrame ?? CGRect(origin:.zero,size:preferred)
        let frame=ControlWindowLayout.frame(current:area,area:area,preferred:preferred)
        let window=KeyControlWindow(contentRect:frame,styleMask:[.borderless,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title="RebeccAI — центр управления"
        window.isReleasedWhenClosed=false; window.isOpaque=false; window.backgroundColor = .clear
        window.contentMinSize=CGSize(width:min(640,area.width),height:min(preferred.height,area.height))
        let host=NSHostingView(rootView:ControlView(model:model,tools:tools,chat:chat,navigation:navigation,
            close:{ [weak window] in window?.performClose(nil) },minimize:{ [weak window] in window?.miniaturize(nil) }))
        host.sizingOptions=[]; window.contentView=host
        navigation.onSelectionChange = { [weak window] selection in
            guard let window else { return }
            let area=(window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
            let size=CGSize(width:preferred.width,height:selection == .model ? DesignTokens.current.number("windows.controlCenter.measuredHeights.Модель") : preferred.height)
            window.setFrame(ControlWindowLayout.frame(current:window.frame,area:area,preferred:size),display:true)
        }
        return window
    }
    private final class KeyControlWindow:NSWindow { override var canBecomeKey:Bool { true } }
}
