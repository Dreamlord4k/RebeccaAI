import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class InterfaceGalleryController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSPanel?
    private let phrasePanel = PhrasePanel()
    private let state = GalleryState()
    private var anchor: NSPanel?
    private var panelController: MascotMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 920, height: 780),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "UI Gallery"
        window.delegate = self
        phrasePanel.onOpen = { [weak self] text in self?.state.openedPhrase = text }
        window.contentView = NSHostingView(rootView: InterfaceGallery(state: state, showBubble: { [weak self, weak window] in
            guard let self, let window else { return }
            self.phrasePanel.show(GalleryState.example, beside: self.anchor ?? window, palette: nil)
        }, showBubbleWithPanels: { [weak self] in
            guard let self else { return }
            self.showAttachedChat(approval: false)
            if let anchor = self.anchor { self.phrasePanel.show(GalleryState.example, beside: anchor, palette: nil) }
        }, showAttachedChat: { [weak self] in self?.showAttachedChat(approval: false) },
           showApprovalChat: { [weak self] in self?.showAttachedChat(approval: true) }))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    private func showAttachedChat(approval: Bool) {
        guard panelController?.isVisible != true, let area = NSScreen.main?.visibleFrame else { return }
        anchor?.close()
        let anchor = NSPanel(contentRect: CGRect(x: area.maxX - 176, y: area.minY + 16, width: 160, height: 200),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        anchor.isReleasedWhenClosed = false
        anchor.isOpaque = false
        anchor.backgroundColor = .clear
        anchor.level = .floating
        anchor.contentView = NSHostingView(rootView:
            Text("Опора маскота\nв Gallery")
                .font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.08, green: 0.13, blue: 0.18).opacity(0.9),
                            in: RoundedRectangle(cornerRadius: 16))
        )
        self.anchor = anchor
        let controller = MascotMenuController(mascot: anchor, services: state.services, chat: state.chat,
                                              resources: state.resources, openCenter: {})
        panelController = controller
        phrasePanel.obstacles = { [weak controller] in controller?.visibleFrames ?? [] }
        controller.onPanelsChanged = { [weak self] in self?.phrasePanel.reposition() }
        anchor.orderFrontRegardless()
        controller.toggle()
        if approval { state.requestApproval() }
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}

@MainActor
private final class GalleryState: ObservableObject {
    static let example = "Это длинная реплика для проверки: если она не помещается в две строки, её полный текст должен открываться по нажатию на облачко. Кириллица и символы Ёё остаются читаемыми."
    @Published var openedPhrase = ""
    @Published var showHUD = false
    @Published var showChat = false
    @Published var showControl = false
    @Published var showTypography = false
    @Published var showU8Concepts = false
    @Published var showPalettes = false
    @Published var showRendererProbe = false
    @Published var showMath = false
    @Published var rendererStreaming = false
    @Published var u8Variant = 0
    @Published var typographyVariant: InterfaceTypographyVariant = .a
    @Published var inputText = ""
    @Published var submissions = 0
    @Published var approvalResult = ""
    @Published var selectionStatus = ""
    let services: ToolServices
    let resources = ResourceSampler()
    lazy var metrics = MenuMetricsModel(sampler: resources)
    let galleryRoot: URL?
    lazy var settingsModel: SettingsViewModel? = galleryRoot.map { SettingsViewModel(storeFile: $0.appendingPathComponent("settings.json")) }
    lazy var chat = ChatViewModel(services: services)

    init() {
        galleryRoot = AppStoragePaths.native
        showTypography = CommandLine.arguments.contains("--ui-gallery-typography")
        showMath = CommandLine.arguments.contains("--ui-gallery-math")
        services = ToolServices(logFile: galleryRoot?.appendingPathComponent("tool-log.json"))
        services.settings = Settings()
        services.approvals.inlineEnabled = true
        chat.lines = [ChatLine(role: "Вы", text: "Покажи результат"),
                      ChatLine(role: "Действие", text: "Файл прочитан: пример.txt.",
                               links: [PresentationResult.Link(kind: .file, title: "пример.txt", address: "/tmp/пример.txt")],
                               outcome: .success)]
        chat.estimatedContext = 1350
        chat.lastTelemetry = OllamaTelemetry(promptTokens: 1210, generatedTokens: 96, generationNanoseconds: 3_000_000_000)
        chat.speedHistory = [26, 28, 25, 32]
        services.stressLabel = "Напряжение системы: 4/4"
        services.stressLevel = 4
        services.stressDetails = "CPU Mac: 34% · память: повышенное · swap: 0.0 МиБ/с · тепловое состояние: норма"
        metrics.appCPU = "1.2%"; metrics.appCPURatio = 0.012
        metrics.appMemory = "84 МБ"; metrics.appMemoryRatio = 0.005
        metrics.appCPUDetail = "3 проц.; PID + start, дельта CPU / время / активные CPU"
        metrics.appMemoryDetail = "Сумма phys_footprint процессов; общие страницы могут учитываться повторно"
        metrics.cpu = "34%"; metrics.cpuRatio = 0.34
        metrics.memory = "8 из 16 ГБ"; metrics.memoryRatio = 0.5
        metrics.disk = "180 из 500 ГБ"; metrics.diskRatio = 0.36
        metrics.memoryPressure = "Повышенное"
        metrics.swap = "0.0 МиБ/с"
        metrics.thermal = "Нормальное"
        metrics.thermalDetail = "Тепловое состояние ProcessInfo; проверенного источника °C нет"
        metrics.gpu = "9%"
        metrics.gpuDetail = "Общая загрузка GPU (IORegistry); не доля Ребекки"
        metrics.modelCPU = "12.4%"
        metrics.modelRAM = "4.1 ГБ"
        metrics.modelProcessDetail = "Ollama: один runner, связь с выбранной моделью неоднозначна"
        metrics.ollama = .offline
        for i in 0...20 {
            metrics.history.append(HUDSample(time: Double(i) * 3, cpu: Double(i % 7) / 10,
                                             memory: 0.5, disk: 0.36,
                                             appCPU: 0.01 + Double(i % 5) / 100,
                                             appMemory: 0.005))
        }
    }

    func requestApproval() {
        let request = ApprovalRequest(id: UUID(), name: "run_shell", risk: .shell,
                                      arguments: ["command": .string("printf ok"), "explanation": .string("Тест")],
                                      preview: "printf ok", source: .llm,
                                      resultOrigins: [ToolResultOrigin(tool: "read_text", target: "/tmp/example")])
        Task {
            do { approvalResult = try await services.approvals.approve(request) ? "Разрешено" : "Отменено" }
            catch { approvalResult = "Прервано" }
        }
    }

    func formattedExample(streaming: Bool) {
        let example = #"""
        Ответ с **выделением** и [ссылкой](https://example.com).

        - Первый пункт
        - Второй пункт

        | Метрика | Значение |
        | --- | --- |
        | CPU | 34% |

        Формула $E=mc^2$ и дробь:

        $$
        \frac{1}{2}+\sqrt{x}
        $$

        ```swift
        let answer = 42
        ```

        <script>alert(1)</script>
        ![изображение](https://example.com/pixel.png)
        """#
        let attachment = ChatAttachment(kind: .text, displayName: "пример.txt", mimeType: "text/plain",
                                        byteCount: 12, text: "Пример")
        chat.lines = [ChatLine(role: "Вы", text: "Проверь документ", attachments: [attachment]),
                      ChatLine(role: "Ответ", text: example)]
        chat.streamedText = streaming ? "Незавершённый поток:\n```swift\nlet x = " : ""
        chat.busy = streaming
        chat.activity = streaming ? .generating : .idle
    }

    func malformedExample() {
        chat.busy = false; chat.streamedText = ""; chat.activity = .idle
        chat.lines = [ChatLine(role: "Ответ", text: "Ошибка формулы:\n\\[\n\\unknowncommand{x}\n\\]\n\nНезакрытый блок:\n```swift\nlet x = 1")]
    }

    func longExample() {
        chat.busy = false; chat.streamedText = ""; chat.activity = .idle
        chat.lines = [ChatLine(role: "Ответ", text: String(repeating: "Длинный ответ: **данные** и `код`.\n\n", count: 180))]
    }

    func longTimeline() {
        chat.busy = false; chat.streamedText = ""; chat.activity = .idle
        chat.lines = (0..<40).map { index in
            ChatLine(role: index.isMultiple(of: 2) ? "Вы" : "Ответ",
                     text: "Сообщение \(index + 1): проверка прокрутки, **Markdown**, `код` и кириллица.")
        }
    }

    func longStreamingExample() {
        longTimeline()
        chat.streamedText = "Новый потоковый ответ: проверка индикатора и отсутствия прыжка вниз."
        chat.busy = true
        chat.activity = .generating
    }
}

private struct InterfaceGallery: View {
    @ObservedObject var state: GalleryState
    let showBubble: () -> Void
    let showBubbleWithPanels: () -> Void
    let showAttachedChat: () -> Void
    let showApprovalChat: () -> Void
    private var alternate: CharacterPalette? {
        let data = Data(##"{"primary":"#A5D8FF","secondary":"#FFB86C","danger":"#FF5555","background":"#17202A"}"##.utf8)
        return try? JSONDecoder().decode(CharacterPalette.self, from: data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Проверка оформления · АБВ Ёё Яя · 0123456789").font(.headline)
                Spacer()
                if !state.showTypography {
                    Button("Сравнить типографику A/B") { state.showTypography = true }
                }
            }
            if state.showPalettes {
                PaletteComparisonView(onBack: { state.showPalettes = false })
            } else if state.showMath {
                MathGalleryView(onBack: { state.showMath = false })
            } else if state.showRendererProbe {
                RendererPrototypeView(streaming: $state.rendererStreaming, onBack: { state.showRendererProbe = false })
            } else if state.showU8Concepts {
                U8ConceptGallery(variant: $state.u8Variant, onBack: { state.showU8Concepts = false })
            } else if state.showTypography {
                TypographyGallery(onBack: { state.showTypography = false },
                                  variant: $state.typographyVariant)
            } else if state.showControl, let settings = state.settingsModel {
                Button("К галерее") { state.showControl = false }
                ControlView(model: settings, tools: state.services).frame(height: 520)
            } else if state.showChat {
                HStack(alignment: .top) {
                    VStack {
                        ChatTimeline(chat: state.chat, approvals: state.services.approvals,
                                     theme: InterfaceTheme(palette: nil),
                                     openLink: { state.services.startSelectedWebsite(address: $0.absoluteString, fromHistory: false) },
                                     status: state.selectionStatus)
                        ChatInput(text: $state.inputText, submit: { state.submissions += 1 }, escape: {},
                                  accent: InterfaceTheme(palette: nil).primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(width: 340, height: 340).padding(10).background(Color(red: 0.06, green: 0.08, blue: 0.13))
                    VStack(alignment: .leading) {
                        Button("Тест подтверждения") { state.requestApproval() }
                        Button("Форматированный ответ") { state.formattedExample(streaming: false) }
                        Button("Незавершённый поток") { state.formattedExample(streaming: true) }
                        Button("Ошибочная формула") { state.malformedExample() }
                        Button("Длинный ответ") { state.longExample() }
                        Button("Длинная лента") { state.longTimeline() }
                        Button("Поток в длинной ленте") { state.longStreamingExample() }
                        Button("Тест результата выбора") { state.selectionStatus = "Сайт открыт: https://example.com" }
                        Text("Отправок: \(state.submissions)")
                        Text(state.approvalResult)
                        Button("К палитрам") { state.services.approvals.cancelInline(); state.showChat = false }
                    }
                }
            } else if state.showHUD {
                HStack(alignment: .top) {
                    MascotHUDView(services: state.services, metrics: state.metrics, openCenter: {})
                        .frame(width: 280, height: 360)
                    VStack(alignment: .leading) {
                        Button("Ollama офлайн") { state.metrics.ollama = .offline }
                        Button("Модель загружена") { state.metrics.ollama = .loaded }
                        Button("Модель выгружена") { state.metrics.ollama = .unloaded }
                        Button("Проверить Ollama") { Task { state.metrics.ollama = await state.services.modelStatus() } }
                        Divider()
                        Button("Idle: приложение") {
                            state.metrics.appCPU = "1.2%"; state.metrics.appCPURatio = 0.012
                            state.metrics.appMemory = "84 МБ"; state.metrics.appMemoryRatio = 0.005
                            state.metrics.modelCPU = "Не запущено"; state.metrics.modelRAM = "Не запущено"
                            state.metrics.modelProcessDetail = "Ollama не держит выбранную модель в памяти."
                            state.services.stressLabel = "Напряжение системы: 0/4"
                            state.services.stressLevel = 0
                        }
                        Button("Генерация: модель") {
                            state.metrics.appCPU = "18.0%"; state.metrics.appCPURatio = 0.18
                            state.metrics.modelCPU = "42.0%"; state.metrics.modelRAM = "4.1 ГБ"
                            state.metrics.modelProcessDetail = "Ollama: один runner; общий backend, не сумма Ребекки"
                            state.services.stressLabel = "Напряжение системы: 2/4"
                            state.services.stressLevel = 2
                        }
                        Button("GPU недоступен") {
                            state.metrics.gpu = "Недоступно"
                            state.metrics.gpuDetail = "AGXAccelerator не найден; GPU Ребекки недоступен"
                        }
                        Button("GPU 43% (общий)") {
                            state.metrics.gpu = "43%"
                            state.metrics.gpuDetail = "Общая загрузка GPU (IORegistry); не доля Ребекки"
                        }
                        Button("Напряжение 4") {
                            state.services.stressLabel = "Напряжение системы: 4/4"
                            state.services.stressLevel = 4
                            state.services.stressDetails = "CPU Mac: 34% · память: критическое · swap: 2.0 МиБ/с · тепловое состояние: высокое"
                        }
                        Button("К палитрам") { state.showHUD = false }
                    }
                }
            } else {
            HStack(alignment: .top, spacing: 20) {
                sample("Запасная палитра", theme: InterfaceTheme(palette: nil))
                sample("Другой пак", theme: InterfaceTheme(palette: alternate))
            }
            Button("Показать облачко", action: showBubble)
            Button("Проверить облачко с панелями", action: showBubbleWithPanels)
            Button("Сравнить форматирование") { state.showRendererProbe = true }
            Button("Показать математику") { state.showMath = true }
            Button("Сравнить варианты U8") { state.showU8Concepts = true }
            Button("Сравнить палитры") { state.showPalettes = true }
            Button("Показать HUD") { state.showHUD = true }
            Button("Показать чат") { state.showChat = true }
            if state.galleryRoot != nil { Button("Показать центр") { state.showControl = true } }
            Button("Проверить прикрепление") { showAttachedChat() }
            Button("Проверить прикрепление с подтверждением") { showApprovalChat() }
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
