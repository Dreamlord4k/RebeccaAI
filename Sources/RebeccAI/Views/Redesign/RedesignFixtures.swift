import AppKit
import RebeccAICore
import SwiftUI

enum RedesignFixture: String, CaseIterable, Identifiable {
    case components, stream, empty, permission, offline, longText, loading, reduceMotion, mode, recording, transcribing, compact, voiceLocked, menu, telemetry, telemetryHot, telemetryUnknown, expanded, expandedCompact, centerCharacter, centerChats, centerMemory, centerModel, centerSites, centerQuiet, centerObsidian, centerSystem, centerJournal, centerCompact, centerError, thought, formats, approval, approvalLong, cards, reminder, voiceReduced, genericMarks, transparency, voiceLong
    var id: String { rawValue }
    var controlSection:ControlSection? {
        switch self {
        case .centerCharacter,.centerCompact,.centerError: .character
        case .centerChats: .chats
        case .centerMemory: .memory
        case .centerModel: .model
        case .centerSites: .sites
        case .centerQuiet: .quiet
        case .centerObsidian: .obsidian
        case .centerSystem: .system
        case .centerJournal: .journal
        default: nil
        }
    }
    @MainActor var size: CGSize {
        if controlSection != nil { return self == .centerCompact ? CGSize(width:640,height:480) : CGSize(width:860,height:self == .centerModel ? 860 : 620) }
        return fixtureSize
    }
    @MainActor private var fixtureSize:CGSize {
        switch self {
        case .thought: CGSize(width:860,height:430)
        case .formats: CGSize(width:900,height:671)
        case .approval: CGSize(width:360,height:ApprovalView.preferredHeight(for:RedesignSupplementalFixture.request()))
        case .approvalLong: CGSize(width:360,height:400)
        case .reminder: CGSize(width:320,height:240)
        case .menu: CGSize(width:320,height:420)
        case .telemetry, .telemetryHot, .telemetryUnknown: CGSize(width:320,height:448)
        case .expanded: CGSize(width:960,height:720)
        case .expandedCompact: CGSize(width:600,height:480)
        case .genericMarks: CGSize(width:760,height:600)
        case .components: CGSize(width: 760, height: 600)
        case .compact: CGSize(width: 320, height: 480)
        default: CGSize(width: 420, height: 720)
        }
    }
    var frameID: String {
        switch self {
        case .centerCharacter: "wRmfz"
        case .centerChats: "fHwWA"
        case .centerMemory: "QMUOl"
        case .centerModel: "gH6sl"
        case .centerSites: "YDJyS"
        case .centerQuiet: "Rzhq6"
        case .centerObsidian: "A7FdIp"
        case .centerSystem: "y2mIPn"
        case .centerJournal: "NbYvy"
        case .centerCompact: "center-compact"
        case .centerError: "center-error"
        case .thought: "fhtDW"
        case .formats: "iaOkk"
        case .approval: "approval"
        case .approvalLong: "approval-long"
        case .cards: "task-card"
        case .reminder: "reminder-card"
        case .menu: "U4LRBZ"
        case .telemetry: "FZLBG"
        case .telemetryHot: "McfsB"
        case .telemetryUnknown: "telemetry-unknown"
        case .expanded: "IAjsf"
        case .expandedCompact: "expanded-compact"
        case .voiceLong: "voice-long-draft"
        case .voiceReduced: "voice-reduced-motion"
        case .genericMarks: "generic-marks"
        case .transparency: "reduced-transparency"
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
    let settings = SettingsViewModel(autoLoad:false)
    let navigation=ControlNavigation()
    let windowState = ChatWindowState()
    let metrics = MenuMetricsModel(sampler:ResourceSampler())
    lazy var memory = MemoryManagementModel(tools:services)

    init() {
        chat = ChatViewModel(services: services)
        var settings = Settings()
        settings.model.name = "qwen3.5:9b-q4_K_M"
        services.settings = settings
        self.settings.busy=false; self.settings.readOnly=false
        self.settings.addressMigrationPending=false
        self.settings.draft=settings
        self.settings.characterID=""
        self.settings.aliasEntries=[AliasEntry(name:"ulearn",url:"https://ulearn.me")]
        self.settings.topK="20"
        let root = Bundle.main.resourceURL?.appendingPathComponent("characters")
            ?? DesignTokens.sourceRoot.appendingPathComponent("characters")
        let pack=CharacterPackLoader.select(root:root,preferredID:nil)
        services.characterAssetsURL=pack?.root
        services.characterDisplayName=pack?.manifest.displayName
        apply(.stream)
    }
    func apply(_ fixture: RedesignFixture) {
        self.fixture = fixture
        if let section=fixture.controlSection { navigation.selection=section }
        settings.message = fixture == .centerError ? "Не удалось сохранить настройки. Проверьте значения полей и повторите." : ""
        settings.errors = fixture == .centerError ? ["model.name"] : []
        chat.taskCard=nil; chat.announcement=nil; chat.attachmentError=nil
        chat.lines = []; chat.input = ""; chat.message = ""; chat.streamedText = ""
        chat.busy = false; chat.canRetry = false; chat.activity = .idle
        chat.estimatedContext = 980; chat.estimatedContextLimit = 8192
        services.status = ""; windowState.expanded = fixture == .expanded || fixture == .expandedCompact
        services.quietStatus = ""
        metrics.cpu="10%"; metrics.cpuRatio=0.1; metrics.memory="20,0 из 32 ГБ"; metrics.memoryRatio=0.625
        metrics.gpu="6%"; metrics.gpuRatio=0.06; metrics.disk="189 из 460 ГБ · 41%"; metrics.diskRatio=0.41
        metrics.thermal="нормальное"; metrics.serviceText="онлайн"; metrics.modelText="выгружена"
        metrics.modelCPU="нет данных"; metrics.modelMemory="нет данных"; metrics.history.reset()
        for i in 0..<12 { metrics.history.append(HUDSample(time:Double(i),cpu:Double(i%4+1)/15,memory:0.625,disk:0.41,gpu:Double(i%5+1)/20)) }
        if fixture == .telemetryHot { metrics.cpu="94%"; metrics.cpuRatio=0.94; metrics.thermal="высокое" }
        if fixture == .telemetryUnknown {
            metrics.cpu="—"; metrics.cpuRatio=nil; metrics.memory="—"; metrics.memoryRatio=nil
            metrics.gpu="—"; metrics.gpuRatio=nil; metrics.disk="—"; metrics.diskRatio=nil; metrics.history.reset()
            metrics.serviceText="недоступен"; metrics.modelText="нет данных"; metrics.thermal="—"
        }
        chat.conversations=["Утренний бриф","Разбор daily_note","Проверка shell-доступа"].map { title in
            ConversationIndexEntry(session:ConversationSessionRecord(title:title))
        }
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
        if fixture == .voiceLong {
            chat.input=String(repeating:"Длинный черновик остаётся доступен при диктовке.\n",count:8)
            chat.attachmentError="Пример ошибки вложения. Черновик сохранён."
        }
        if fixture == .cards {
            let date=TaskDate.format(Date(),timeZone:.current)
            chat.taskCard=TaskCardState(date:date,tasks:[TaskItem(id:"fixture",title:"Подготовить бриф",date:date,isCompleted:false,order:1,source:.local)],source:.local,message:"Пример карточки; реальные задачи не изменяются.")
        }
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
