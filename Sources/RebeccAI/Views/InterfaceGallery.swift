import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class InterfaceGalleryController: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "UI Gallery"
        window.contentView = NSHostingView(rootView: InterfaceGallery())
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private struct InterfaceGallery: View {
    private var alternate: CharacterPalette? {
        let data = Data(##"{"primary":"#A5D8FF","secondary":"#FFB86C","danger":"#FF5555","background":"#17202A"}"##.utf8)
        return try? JSONDecoder().decode(CharacterPalette.self, from: data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Проверка оформления · АБВ Ёё Яя · 0123456789").font(.headline)
            HStack(alignment: .top, spacing: 20) {
                sample("Запасная палитра", theme: InterfaceTheme(palette: nil))
                sample("Другой пак", theme: InterfaceTheme(palette: alternate))
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.black).foregroundStyle(.white)
    }

    private func sample(_ title: String, theme: InterfaceTheme) -> some View {
        InterfaceCard(theme: theme) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline).foregroundStyle(theme.primary)
                Text("ТЕЛЕМЕТРИЯ · CPU 24% · RAM 8 / 16 ГБ")
                    .font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.telemetry)
                Text("Привет! Это реплика с кириллицей Ёё.")
                Text("КРИТИЧЕСКАЯ НАГРУЗКА 4/4").foregroundStyle(theme.danger)
                Text("Текст подтверждения остаётся читаемым.")
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
