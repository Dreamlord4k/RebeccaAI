import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class InterfaceGalleryController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSPanel?
    private let phrasePanel = PhrasePanel()
    private let state = GalleryState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "UI Gallery"
        window.delegate = self
        phrasePanel.onOpen = { [weak self] text in self?.state.openedPhrase = text }
        window.contentView = NSHostingView(rootView: InterfaceGallery(state: state) { [weak self, weak window] in
            guard let self, let window else { return }
            self.phrasePanel.show(GalleryState.example, beside: window, palette: nil)
        })
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}

@MainActor
private final class GalleryState: ObservableObject {
    static let example = "Это длинная реплика для проверки: если она не помещается в две строки, её полный текст должен открываться по нажатию на облачко. Кириллица и символы Ёё остаются читаемыми."
    @Published var openedPhrase = ""
}

private struct InterfaceGallery: View {
    @ObservedObject var state: GalleryState
    let showBubble: () -> Void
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
            Button("Показать облачко", action: showBubble)
            if !state.openedPhrase.isEmpty { Text(state.openedPhrase).accessibilityIdentifier("openedPhrase") }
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
