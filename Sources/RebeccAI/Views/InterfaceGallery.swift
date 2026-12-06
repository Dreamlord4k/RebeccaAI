import AppKit
import SwiftUI

@MainActor
final class InterfaceGalleryController:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private var window:NSPanel?
    func applicationDidFinishLaunching(_ notification:Notification) {
        let area=NSScreen.main?.visibleFrame ?? CGRect(x:0,y:0,width:1280,height:800)
        let size=CGSize(width:min(1120,area.width),height:min(900,area.height))
        let window=NSPanel(contentRect:CGRect(origin:area.origin,size:size),
            styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        window.title="U10 — галерея интерфейса";window.delegate=self
        window.contentView=NSHostingView(rootView:RedesignGallery())
        window.center();window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true);self.window=window
    }
    func windowWillClose(_ notification:Notification) { NSApp.terminate(nil) }
}
