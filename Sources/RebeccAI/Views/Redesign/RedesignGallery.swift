import AppKit
import RebeccAICore
import SwiftUI

enum RedesignFixture: String, CaseIterable, Identifiable {
    case components, stream, empty, permission, offline, longText, loading, reduceMotion, mode, recording, transcribing, compact, voiceLocked
    var id: String { rawValue }
    var size: CGSize {
        switch self {
        case .components: CGSize(width: 760, height: 600)
        case .compact: CGSize(width: 320, height: 480)
        default: CGSize(width: 420, height: 720)
        }
    }
    var frameID: String {
        switch self {
        case .components: "components"
        case .compact: "chat-compact"
        case .voiceLocked: "voice-locked"
        case .stream: "A6IvRb"
        case .empty: "y7nhE7"
        case .permission: "X9MVQ"
        case .offline: "mI97e"
        case .longText: "ZgcHW"
        case .loading: "MENVz"
        case .reduceMotion: "C2tsi2"
        case .mode: "SO8kw"
        case .recording: "djlGn"
        case .transcribing: "yvWeZ"
        }
    }
}

@MainActor
final class RedesignGalleryModel: ObservableObject {
    @Published var fixture: RedesignFixture = .stream
    let services = ToolServices(logFile: AppStoragePaths.file("fixture-log.json"))
    let chat: ChatViewModel
    let voice = VoiceChatController(runtime: nil)
    let windowState = ChatWindowState()

    init() {
        chat = ChatViewModel(services: services)
        var settings = Settings()
        settings.model.name = "qwen3.5:9b-q4_K_M"
        services.settings = settings
        let root = Bundle.main.resourceURL?.appendingPathComponent("characters")
            ?? DesignTokens.sourceRoot.appendingPathComponent("characters")
        services.characterAssetsURL = CharacterPackLoader.select(root: root, preferredID: nil)?.root
        apply(.stream)
    }
    func apply(_ fixture: RedesignFixture) {
        self.fixture = fixture
        chat.lines = []; chat.input = ""; chat.message = ""; chat.streamedText = ""
        chat.busy = false; chat.canRetry = false; chat.activity = .idle
        chat.estimatedContext = 980; chat.estimatedContextLimit = 8192
        services.status = ""; windowState.expanded = false
        let date = Calendar.current.date(bySettingHour: 21, minute: 4, second: 0, of: Date())!
        if fixture == .empty || fixture == .components { return }
        if fixture == .loading {
            chat.busy = true; chat.activity = .waiting; chat.message = "Модель загружается"; return
        }
        chat.lines = [
            ChatLine(role: "Ответ", text: "Пока тебя не было, я посмотрела daily_note: два пункта просрочены, один перенесён на завтра. Ничего не меняла.", timestamp: date),
            ChatLine(role: "Вы", text: "Собери утренний бриф по daily_note за вчера.", timestamp: date),
            ChatLine(role: "Ответ", text: "Прочитала заметки: три задачи, один дедлайн — 18:00. Третью перенесла, вчера ты её отложил.", timestamp: date),
            ChatLine(role: "Действие", text: "Файл прочитан: daily_note.md.", outcome: .success, timestamp: date, toolName: "read_text")
        ]
        chat.input = "Добавь в бриф пункт про ревью PR."
        switch fixture {
        case .stream, .mode, .recording, .transcribing, .reduceMotion, .compact, .voiceLocked:
            chat.streamedText = "Дальше соберу ссылки на встречи и отправлю всё в заметку."
            chat.busy = fixture == .stream || fixture == .reduceMotion
            chat.activity = chat.busy ? .generating : .idle
        case .longText:
            chat.lines = [ChatLine(role: "Ответ", text: String(repeating: "**Длинный ответ.** Проверка переноса текста, таблиц и ссылок.\n\n", count: 25), timestamp: date)]
        case .offline:
            chat.message = "Не удалось подключиться к Ollama. Запусти Ollama и повтори запрос."
            chat.canRetry = true; chat.streamedText = ""
        case .permission:
            chat.message = "Нет доступа к микрофону. Разреши доступ RebeccAI в настройках конфиденциальности macOS."
        default: break
        }
    }
}

struct RedesignFixtureView: View {
    @ObservedObject var model: RedesignGalleryModel
    var body: some View {
        Group {
            if model.fixture == .components {
                ComponentGallery(packRoot: model.services.characterAssetsURL)
            } else {
                RedesignChatPanel(dismiss: {}, services: model.services, approvals: model.services.approvals,
                    chat: model.chat, windowState: model.windowState, voice: model.voice, interactive: false)
                    .overlay(alignment: .bottom) {
                        if model.fixture == .recording || model.fixture == .voiceLocked {
                            VoiceOverlayContent(title: "ЗАПИСЬ", elapsed: "0:02", level: 0.6, locked: model.fixture == .voiceLocked, stop: model.fixture == .voiceLocked ? {} : nil, cancel: {})
                                .padding(.horizontal, 14).padding(.bottom, 124)
                        } else if model.fixture == .mode {
                            HStack { ThinkingModePopover(chat: model.chat, close: {}); Spacer() }
                                .padding(.leading, 14).padding(.bottom, 114)
                        } else if model.fixture == .transcribing {
                            VoiceOverlayContent(title: "РАСШИФРОВКА", cancel: {})
                                .padding(.horizontal, 14).padding(.bottom, 124)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }.frame(width: model.fixture.size.width, height: model.fixture.size.height)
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

@MainActor
enum RedesignSnapshots {
    static func write(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = RedesignGalleryModel()
        var records: [[String: Any]] = []
        for fixture in RedesignFixture.allCases {
            model.apply(fixture)
            let size = fixture.size
            let host = NSHostingView(rootView: RedesignFixtureView(model: model))
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.layoutSubtreeIfNeeded()
            for scale in [1, 2] {
                guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                    pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw SnapshotError.bitmap }
                bitmap.size = size
                host.cacheDisplay(in: host.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { throw SnapshotError.bitmap }
                let file = "\(fixture.frameID)-\(scale)x.png"
                try png.write(to: directory.appendingPathComponent(file))
                records.append(["fixture": fixture.rawValue, "frame": fixture.frameID, "file": file,
                                "width": bitmap.pixelsWide, "height": bitmap.pixelsHigh])
                // Save after each frame so an interrupted run preserves completed evidence.
                let data = try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
            }
            let accessibility = NativeAccessibilityAudit.nodes(in: host)
            let axData = try JSONSerialization.data(withJSONObject: accessibility, options: [.prettyPrinted, .sortedKeys])
            try axData.write(to: directory.appendingPathComponent("\(fixture.frameID)-accessibility.json"), options: .atomic)
            window.contentView = nil
        }
        print("PASS: \(records.count) native U10 gallery snapshots")
    }
    private enum SnapshotError: Error { case bitmap }
}
