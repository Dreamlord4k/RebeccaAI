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
    @Published var showHUD = false
    let services = ToolServices()
    let metrics = MenuMetricsModel()

    init() {
        services.settings = Settings()
        services.stressLabel = "Нагрузка: 4/4"
        services.stressLevel = 4
        metrics.cpu = "34%"; metrics.cpuRatio = 0.34
        metrics.memory = "8 из 16 ГБ"; metrics.memoryRatio = 0.5
        metrics.disk = "180 из 500 ГБ"; metrics.diskRatio = 0.36
        metrics.thermal = "Нормальное"
        metrics.ollama = .offline
        for i in 0...20 {
            metrics.history.append(HUDSample(time: Double(i) * 3, cpu: Double(i % 7) / 10,
                                             memory: 0.5, disk: 0.36))
        }
    }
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
            if state.showHUD {
                HStack(alignment: .top) {
                    MascotHUDView(services: state.services, metrics: state.metrics, openCenter: {})
                        .frame(width: 280, height: 360)
                    VStack(alignment: .leading) {
                        Button("Ollama офлайн") { state.metrics.ollama = .offline }
                        Button("Модель загружена") { state.metrics.ollama = .loaded }
                        Button("Модель выгружена") { state.metrics.ollama = .unloaded }
                        Button("Проверить Ollama") { Task { state.metrics.ollama = await state.services.modelStatus() } }
                        Button("К палитрам") { state.showHUD = false }
                    }
                }
            } else {
            HStack(alignment: .top, spacing: 20) {
                sample("Запасная палитра", theme: InterfaceTheme(palette: nil))
                sample("Другой пак", theme: InterfaceTheme(palette: alternate))
            }
            Button("Показать облачко", action: showBubble)
            Button("Показать HUD") { state.showHUD = true }
            if !state.openedPhrase.isEmpty { Text(state.openedPhrase).accessibilityIdentifier("openedPhrase") }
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
