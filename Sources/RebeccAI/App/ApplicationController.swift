import AppKit
import RebeccAICore

@MainActor
final class ApplicationController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var control: NSWindow?
    private var mascot: NSPanel?
    private var mascotInteraction: MascotInteraction?
    private var mascotMotion: MascotMotionController?
    private var resources: ResourceSampler?
    private let phrasePanel = PhrasePanel()
    private var characterPack: CharacterPack?
    private var initiative = InitiativePolicy()
    private var lastDeviceSample: TimeInterval = -.infinity
    private var batterySample: (Double?, Bool?) = (nil, nil)
    private var diskUsed: Double?
    private var poseReset: Task<Void, Never>?
    private var mascotMenu: MascotMenuController?
    private var statusItem: NSStatusItem?
    private let settings = SettingsViewModel(autoLoad: false)
    private let tools = ToolServices()
    private let hotkeys = GlobalHotkeyController()
    private let selectionCapture = SelectionCaptureService()
    private var selectionTranslation: SelectionTranslationSession?
    private lazy var chat = ChatViewModel(
        services: tools,
        conversationStore: ConversationStore(root: AppStoragePaths.file("conversations"))
    )
    private let positionStore = WindowPositionStore()
    private var lastPosition: MascotPosition?
    private var reminderRuntime: ReminderRuntime?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let control = WindowFactory.control(model: settings, tools: tools, chat: chat)
        control.delegate = self
        self.control = control
        let resources = ResourceSampler()
        self.resources = resources
        let reminderRuntime = ReminderRuntime(service: tools.reminders) { wake in
            NSLog("RebeccAI reminders: %d pending, %d overdue, reason=%@",
                  wake.pending.count, wake.overdue.count, wake.reason.rawValue)
        }
        self.reminderRuntime = reminderRuntime
        reminderRuntime.start()

        let primary = NSScreen.screens.first
        let saved = positionStore.load(primaryTopY: Double(primary?.frame.maxY ?? 0), windowHeight: 200)
        let initial = MascotPositioning.restored(
            saved,
            on: displayAreas(),
            primaryID: primary.map(screenID) ?? 0,
            size: NSSize(width: 160, height: 200)
        )
        lastPosition = initial
        let mascot = WindowFactory.mascot(origin: initial?.origin)
        self.mascot = mascot
        settings.onApplied = { [weak self] settings in
            self?.tools.settings = settings
            self?.applyWindowSettings(settings)
            self?.hotkeys.apply(settings.hotkeys)
        }
        settings.validateHotkey = { [weak self] settings in
            self?.hotkeys.validate(settings)
        }
        hotkeys.onStatusChange = { [weak self] text in
            self?.settings.hotkeyStatus = text
        }
        let translationSession = SelectionTranslationSession(capture: selectionCapture) { [weak self] snapshot in
            guard let self else { throw SelectionTranslationError.unavailable("приложение закрыто") }
            return try await self.tools.translateSelection(snapshot)
        }
        translationSession.onStateChange = { [weak self] state in
            self?.renderSelectionState(state)
        }
        selectionTranslation = translationSession
        hotkeys.onTrigger = { [weak self] in
            self?.selectionTranslation?.trigger()
        }
        chat.onNewChat = { [weak self] in
            self?.selectionTranslation?.clear()
            self?.phrasePanel.dismissTranslation()
        }
        NSLog("RebeccAI accessibility: %@", AXSelectionReader.isTrusted() ? "trusted" : "not trusted")
        chat.saveSiteAlias = { [weak self] name, url in
            guard let self else { throw SettingsStoreError.loadRequired }
            try await self.settings.saveSiteAlias(name: name, url: url)
        }
        settings.onFinishedLoading = { [weak self] in
            guard let self else { return }
            Task { await self.chat.restoreArchive() }
        }
        settings.retentionPreviewHandler = { [weak self] history in
            await self?.chat.retentionPreview(history)
        }
        settings.retentionCleanupHandler = { [weak self] history in
            await self?.chat.cleanupOldConversations(history)
        }
        mascotMenu = MascotMenuController(mascot: mascot, services: tools, chat: chat, resources: resources,
                                          openCenter: { [weak self] in self?.openControl() })
        mascotMenu?.onChatOpened = { [weak self] in self?.consumeSelectionTranslation() }
        phrasePanel.obstacles = { [weak self] in self?.mascotMenu?.visibleFrames ?? [] }
        mascotMenu?.onPanelsChanged = { [weak self] in self?.phrasePanel.reposition() }
        tools.previewPhrase = { [weak self] in self?.previewPhrase() }
        phrasePanel.onOpen = { [weak self] phrase in
            self?.chat.announcement = phrase
            self?.mascotMenu?.show()
        }
        phrasePanel.onOpenTranslation = { [weak self] in
            self?.mascotMenu?.show()
        }
        if let view = mascot.contentView as? MascotView {
            view.onClick = { [weak self] in self?.mascotMenu?.toggle() }
            mascotInteraction = MascotInteraction(panel: mascot, view: view)
            mascotMotion = MascotMotionController(view: view)
            mascotMotion?.onMotion = { [weak self] frame in
                guard let self else { return }
                let visible = self.control?.isVisible == true || self.mascotMenu?.isVisible == true
                let offset = visible ? frame.glitchOffset : 0
                if self.tools.interfaceGlitch != offset { self.tools.interfaceGlitch = offset }
            }
            mascotMotion?.onQuietChange = { [weak self] quiet in
                guard quiet, let self, !self.phrasePanel.isShowingTranslation else { return }
                self.phrasePanel.dismiss()
            }
            mascotMotion?.onQuietStatusChange = { [weak self] status in self?.tools.quietStatus = status }
            resources.onStressUpdate = { [weak self, weak view] state, input, onBattery in
                guard let self, let view else { return }
                self.tools.stressLabel = state.stale ? "Напряжение системы: нет данных" : "Напряжение системы: \(state.level)/4"
                self.tools.stressLevel = state.stale ? nil : state.level
                let cpu = input.cpuPercent.map { String(format: "%.0f%%", $0) } ?? "нет данных"
                let swap = input.swapBytesPerSecond.map { String(format: "%.1f МиБ/с", $0 / 1_048_576) } ?? "нет данных"
                let memory: String
                if let pressure = input.memoryPressure {
                    memory = pressure >= 0.6 ? "критическое" : (pressure > 0 ? "повышенное" : "нормальное")
                } else { memory = "нет сигнала" }
                let thermal: String
                switch input.thermal {
                case .nominal: thermal = "норма"
                case .fair: thermal = "умеренно"
                case .serious: thermal = "высокое"
                case .critical: thermal = "критическое"
                case .unknown: thermal = "нет данных"
                }
                self.tools.stressDetails = "CPU Mac: \(cpu) · память: \(memory) · swap: \(swap) · тепловое состояние: \(thermal)"
                view.setStress(state.level)
                self.mascotMotion?.setStress(state.level)
                self.mascotMotion?.setPower(onBattery)
                self.considerPhrase(cpu: input.cpuPercent)
            }
            resources.start()
            tools.onPoseChange = { [weak self, weak view] pose in
                guard let self, let view else { return }
                self.poseReset?.cancel()
                view.setPose(pose)
                if pose == .pleased || pose == .error || pose == .speaking {
                    self.poseReset = Task { @MainActor [weak view] in
                        try? await Task.sleep(nanoseconds: pose == .error ? 3_000_000_000 : 2_000_000_000)
                        guard !Task.isCancelled else { return }
                        view?.setPose(.idle)
                    }
                }
            }
            mascotInteraction?.onPositionChanged = { [weak self] in self?.saveMascotPosition() }
        }
        mascot.orderFrontRegardless()
        settings.start()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "◈"
        item.button?.toolTip = "RebeccAI"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Открыть центр", action: #selector(openControl), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Вернуть маскота", action: #selector(restoreMascot), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Выход", action: #selector(quit), keyEquivalent: ""))
        for item in menu.items { item.target = self }
        item.menu = menu
        statusItem = item

    }

    @objc private func openControl() {
        guard let control else { return }
        if control.isMiniaturized { control.deminiaturize(nil) }
        control.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func restoreMascot() {
        guard let mascot else { return }
        mascotInteraction?.cancelInertia()
        // Deliberate policy: return to the primary display when the saved display
        // disappeared; the user can drag the mascot back to any connected screen.
        let area = NSScreen.screens.first?.visibleFrame ?? mascot.frame
        mascot.setFrameOrigin(WindowPlacement.mascotOrigin(in: area, size: mascot.frame.size))
        mascot.orderFrontRegardless()
        saveMascotPosition()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === control {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        selectionTranslation?.clear()
        hotkeys.stop()
        mascotInteraction?.stop()
        mascotMotion?.stop()
        resources?.stop()
        reminderRuntime?.stop()
        phrasePanel.dismiss()
        poseReset?.cancel()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard let mascot else { return }
        mascotInteraction?.cancelInertia()
        let restored = MascotPositioning.restored(
            lastPosition,
            on: displayAreas(),
            primaryID: NSScreen.screens.first.map(screenID) ?? 0,
            size: mascot.frame.size
        )
        if let restored {
            mascot.setFrameOrigin(restored.origin)
            lastPosition = restored
            positionStore.save(restored)
        }
    }

    private func saveMascotPosition() {
        guard let mascot else { return }
        let screen = mascot.screen ?? NSScreen.screens.first
        let position = MascotPosition(
            displayID: screen.map(screenID) ?? 0,
            x: mascot.frame.minX,
            y: mascot.frame.minY
        )
        lastPosition = position
        positionStore.save(position)
    }

    private func renderSelectionState(_ state: SelectionTranslationSession.State) {
        switch state {
        case .idle:
            phrasePanel.dismissTranslation()
        case .capturing:
            phrasePanel.dismissTranslation()
            NSLog("S7 state: capturing")
        case .translating:
            NSLog("S7 state: translating")
            if let mascot {
                phrasePanel.showTranslationWaiting(beside: mascot, palette: tools.characterPalette)
            }
        case .ready(let result):
            NSLog("S7 selection ready: target=%@ chars=%d",
                  result.target.shortCode, result.text.count)
            if let mascot {
                phrasePanel.showTranslation(result, beside: mascot, palette: tools.characterPalette)
            }
        case .failed(let failure):
            NSLog("S7 selection failed: %@", failure.message)
            if let mascot {
                phrasePanel.showTranslationError(failure.message, beside: mascot, palette: tools.characterPalette)
            }
        }
    }

    private func consumeSelectionTranslation() {
        guard let result = selectionTranslation?.consumePending() else { return }
        chat.appendSelectionTranslation(result)
        phrasePanel.dismissTranslation()
    }

    private func applyWindowSettings(_ settings: Settings) {        guard let mascot else { return }
        let root = Bundle.main.resourceURL?.appendingPathComponent("characters", isDirectory: true)
        if let view = mascot.contentView as? MascotView, let root {
            let pack = CharacterPackLoader.select(root: root, preferredID: settings.characterId)
            if let pack {
                characterPack = pack
                tools.characterPalette = pack.manifest.palette
                tools.approvals.palette = pack.manifest.palette
                tools.characterIdentity = pack.manifest.identity
                tools.speechStyle = pack.manifest.speechStyle
                tools.conversationGuidance = pack.manifest.conversationGuidance
                tools.dialogueExamples = pack.manifest.dialogueExamples
                view.setPack(pack)
            } else if !CharacterPackLoader.keepCurrentOnFailure(currentID: characterPack?.manifest.id, preferredID: settings.characterId) {
                characterPack = nil
                tools.characterPalette = nil
                tools.approvals.palette = nil
                tools.characterIdentity = nil
                tools.speechStyle = nil
                tools.conversationGuidance = nil
                tools.dialogueExamples = nil
                view.setPack(nil)
            }
        }
        resources?.setEnergySaving(settings.energy.enabled)
        mascotMotion?.apply(settings)
        mascotMenu?.dismiss()
        mascot.collectionBehavior = settings.showOverFullscreen
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.canJoinAllSpaces, .fullScreenNone]
    }

    private func previewPhrase() {
        guard let mascot, let pack = characterPack else { return }
        Task { [weak self, weak mascot] in
            guard let self, let mascot else { return }
            let name = await tools.resolvedAddress()
            let phrase = PhraseSelector.choose(book: pack.phrases, event: "idle", emotion: "neutral", userName: name)
                ?? "Я на месте."
            phrasePanel.show(phrase, beside: mascot, palette: pack.manifest.palette)
        }
    }

    private func considerPhrase(cpu: Double?) {
        guard !phrasePanel.isShowingTranslation else { return }
        guard let mascot, let pack = characterPack, let settings = tools.settings else { return }
        let quiet = mascotMotion?.quiet ?? true
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastDeviceSample >= 60 {
            let battery = SystemAdapter().batteryInfo()
            batterySample = (battery.percent, battery.onBattery)
            let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
            if let total = disk?.volumeTotalCapacity, let available = disk?.volumeAvailableCapacity, total > 0 {
                diskUsed = 100 * (1 - Double(available) / Double(total))
            } else { diskUsed = nil }
            lastDeviceSample = now
        }
        guard let event = initiative.event(cpu: cpu, battery: batterySample.0, onBattery: batterySample.1,
                                          diskUsed: diskUsed, quiet: quiet, liveliness: settings.liveliness, now: now) else { return }
        Task { [weak self, weak mascot] in
            guard let self, let mascot else { return }
            let name = await tools.resolvedAddress()
            guard let phrase = PhraseSelector.choose(book: pack.phrases, event: event,
                                                      emotion: event == "cpu_high" ? "irritated" : "neutral",
                                                      userName: name) else { return }
            phrasePanel.show(phrase, beside: mascot, palette: pack.manifest.palette)
        }
    }

    private func displayAreas() -> [DisplayArea] {
        NSScreen.screens.map { DisplayArea(id: screenID($0), workArea: $0.visibleFrame) }
    }

    private func screenID(_ screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
