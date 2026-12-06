import AppKit
import RebeccAICore

@MainActor
final class ApplicationController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var control: NSWindow?
    private var mascot: NSPanel?
    private var mascotInteraction: MascotInteraction?
    private var mascotMotion: MascotMotionController?
    private var resources: ResourceSampler?
    private let bubbles = BubblePresenter()
    private var characterPack: CharacterPack?
    private var initiative = InitiativePolicy()
    private var lastDeviceSample: TimeInterval = -.infinity
    private var batterySample: (Double?, Bool?) = (nil, nil)
    private var diskUsed: Double?
    private var poseReset: Task<Void, Never>?
    private var mascotMenu: MascotMenuController?
    private var statusItem: NSStatusItem?
    private let controlNavigation = ControlNavigation()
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
    private var taskRuntime: TaskRuntime?
    private var factRuntime: FactRuntime?
    private var factCatalogID: String?
    private var factCatalogCount = 0
    private var factAddress: String?
    private let obsidianSettings = ObsidianSettingsBox()
    private let planningHours = PlanningHoursBox()
    private var reminderGroupOccurrences: [String: [UUID]] = [:]
    private var reminderGroupKinds: [String: ReminderOccurrenceKind] = [:]
    private var reminderEventKinds: [String: ReminderOccurrenceKind] = [:]
    private var reminderSoundKeys: [String: String] = [:]
    private var playedReminderSounds = Set<String>()
    private let reminderSound = ReminderSoundPlayer()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let control = WindowFactory.control(model: settings, tools: tools, chat: chat,navigation:controlNavigation)
        control.delegate = self
        self.control = control
        let resources = ResourceSampler()
        self.resources = resources
        let reminderRuntime = ReminderRuntime(service: tools.reminders) { [weak self] wake in
            await MainActor.run { self?.presentReminderWake(wake) }
        }
        self.reminderRuntime = reminderRuntime
        let settingsBox = obsidianSettings
        let hoursBox = planningHours
        let taskRuntime = TaskRuntime(
            service: tools.tasks,
            obsidian: { settingsBox.value },
            hours: { (hoursBox.morning, hoursBox.review) },
            stateFile: AppStoragePaths.file("task-notices.json")
        ) { [weak self] notice in
            await MainActor.run { self?.presentTaskNotice(notice) ?? false }
        }
        self.taskRuntime = taskRuntime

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
            self?.bubbles.dismissTranslation()
        }
        NSLog("RebeccAI accessibility: %@", AXSelectionReader.isTrusted() ? "trusted" : "not trusted")
        chat.saveSiteAlias = { [weak self] name, url in
            guard let self else { throw SettingsStoreError.loadRequired }
            try await self.settings.saveSiteAlias(name: name, url: url)
        }
        settings.onFinishedLoading = { [weak self] in
            guard let self else { return }
            Task { await self.chat.restoreArchive() }
            self.taskRuntime?.refresh()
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
        bubbles.obstacles = { [weak self] in self?.mascotMenu?.visibleFrames ?? [] }
        mascotMenu?.onPanelsChanged = { [weak self] in self?.bubbles.reposition() }
        tools.previewPhrase = { [weak self] in self?.previewPhrase() }
        bubbles.onOpenPhrase = { [weak self] phrase in
            self?.chat.announcement = phrase
            self?.mascotMenu?.show()
        }
        bubbles.onOpenFact = { [weak self] event in
            guard let self else { return }
            if let id = event.contextID, let fact = self.factRuntime?.fact(id: id) {
                self.chat.showAmbientFact(fact)
            }
            self.mascotMenu?.show()
        }
        bubbles.onFactPresented = { [weak self] event in
            guard let id = event.contextID else { return }
            self?.factRuntime?.recordPresented(id)
        }
        bubbles.onOpenTranslation = { [weak self] in
            self?.mascotMenu?.show()
        }
        mascotMenu?.onOpenSection = { [weak self] section in
            self?.controlNavigation.selection=section
            self?.openControl()
        }
        bubbles.onOpenChat = { [weak self] in
            self?.mascotMenu?.show()
        }
        bubbles.onOpenTask = { [weak self] date in
            guard let self else { return }
            Task { await self.chat.showTaskCard(date: date) }
            self.mascotMenu?.show()
        }
        bubbles.onReminderPresented = { [weak self] event in
            guard let self else { return }
            if let ids = reminderGroupOccurrences[event.id] {
                for id in ids { _ = try? await tools.reminders.markDisplayed(occurrenceID: id) }
                if reminderGroupKinds[event.id] == .due {
                    playReminderSoundIfNeeded(eventID: event.id)
                }
            } else if let id = UUID(uuidString: event.id) {
                _ = try? await tools.reminders.markDisplayed(occurrenceID: id)
                if reminderEventKinds[event.id] == .due {
                    playReminderSoundIfNeeded(eventID: event.id)
                }
            }
        }
        bubbles.onReminderAcknowledge = { [weak self] event in
            guard let self else { return }
            if let ids = reminderGroupOccurrences.removeValue(forKey: event.id) {
                reminderGroupKinds.removeValue(forKey: event.id)
                reminderSoundKeys.removeValue(forKey: event.id)
                for id in ids {
                    do { _ = try await tools.reminders.markAcknowledged(occurrenceID: id) }
                    catch {
                        _ = try? await tools.reminders.markDisplayed(occurrenceID: id)
                        _ = try? await tools.reminders.markAcknowledged(occurrenceID: id)
                    }
                }
            } else if let id = UUID(uuidString: event.id) {
                reminderEventKinds.removeValue(forKey: event.id)
                reminderSoundKeys.removeValue(forKey: event.id)
                do { _ = try await tools.reminders.markAcknowledged(occurrenceID: id) }
                catch {
                    _ = try? await tools.reminders.markDisplayed(occurrenceID: id)
                    _ = try? await tools.reminders.markAcknowledged(occurrenceID: id)
                }
            }
        }
        bubbles.bind(mascot: mascot, palette: characterPack?.manifest.palette)
        reminderRuntime.start()
        taskRuntime.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification, object: nil
        )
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
                self?.bubbles.setQuiet(quiet)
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

    @objc private func systemDidWake() {
        factRuntime?.didWake()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func windowDidChangeScreen(_ notification:Notification) {
        guard Redesign.enabled,let window=notification.object as? NSWindow,window === control,
              let area=window.screen?.visibleFrame else { return }
        window.setFrame(ControlWindowLayout.frame(current:window.frame,area:area,preferred:window.frame.size),display:true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === control {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        mascotMenu?.shutdownNow()
        selectionTranslation?.clear()
        hotkeys.stop()
        mascotInteraction?.stop()
        mascotMotion?.stop()
        resources?.stop()
        reminderRuntime?.stop()
        taskRuntime?.stop()
        factRuntime?.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        bubbles.dismissAll()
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
            bubbles.dismissTranslation()
        case .capturing:
            bubbles.dismissTranslation()
            NSLog("S7 state: capturing")
        case .translating:
            NSLog("S7 state: translating")
            bubbles.showTranslationWaiting()
        case .ready(let result):
            NSLog("S7 selection ready: target=%@ chars=%d",
                  result.target.shortCode, result.text.count)
            bubbles.showTranslation(result)
        case .failed(let failure):
            NSLog("S7 selection failed: %@", failure.message)
            bubbles.showTranslationError(failure.message)
        }
    }

    private func consumeSelectionTranslation() {
        guard let result = selectionTranslation?.consumePending() else { return }
        chat.appendSelectionTranslation(result)
        bubbles.dismissTranslation()
    }

    private func applyWindowSettings(_ settings: Settings) {        guard let mascot else { return }
        let root = Bundle.main.resourceURL?.appendingPathComponent("characters", isDirectory: true)
        if let view = mascot.contentView as? MascotView, let root {
            let pack = CharacterPackLoader.select(root: root, preferredID: settings.characterId)
            if let pack {
                characterPack = pack
                tools.characterPalette = pack.manifest.palette
                tools.characterAssetsURL = pack.root
                bubbles.setPalette(pack.manifest.palette,markRoot:pack.root)
                tools.approvals.palette = pack.manifest.palette
                tools.characterDisplayName = pack.manifest.displayName
                tools.characterIdentity = pack.manifest.identity
                tools.speechStyle = pack.manifest.speechStyle
                tools.conversationGuidance = pack.manifest.conversationGuidance
                tools.dialogueExamples = pack.manifest.dialogueExamples
                view.setPack(pack)
            } else if !CharacterPackLoader.keepCurrentOnFailure(currentID: characterPack?.manifest.id, preferredID: settings.characterId) {
                characterPack = nil
                tools.characterPalette = nil
                tools.characterAssetsURL = nil
                bubbles.setPalette(nil)
                tools.approvals.palette = nil
                tools.characterDisplayName = nil
                tools.characterIdentity = nil
                tools.speechStyle = nil
                tools.conversationGuidance = nil
                tools.dialogueExamples = nil
                view.setPack(nil)
            }
        }
        configureFactRuntime(pack: characterPack, settings: settings)
        obsidianSettings.value = settings.obsidian
        planningHours.morning = settings.planning.morningHour
        planningHours.review = settings.planning.reviewHour
        taskRuntime?.refresh()
        resources?.setEnergySaving(settings.energy.enabled)
        mascotMotion?.apply(settings)
        mascotMenu?.dismiss()
        mascot.collectionBehavior = settings.showOverFullscreen
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.canJoinAllSpaces, .fullScreenNone]
    }

    private func configureFactRuntime(pack: CharacterPack?, settings: Settings) {
        guard let pack, !pack.facts.isEmpty, let catalog = try? AmbientFactCatalog(facts: pack.facts) else {
            factRuntime?.stop()
            factRuntime = nil
            factCatalogID = nil
            factCatalogCount = 0
            return
        }
        if factRuntime != nil, factCatalogID == pack.manifest.id, factCatalogCount == pack.facts.count {
            return
        }
        factRuntime?.stop()
        let runtime = FactRuntime(
            catalog: catalog,
            historyFile: AppStoragePaths.file("ambient-facts.json"),
            context: { [weak self] in
                guard let self else { return AmbientFactContext(enabled: false) }
                let current = self.tools.settings ?? settings
                return AmbientFactContext(
                    enabled: current.ambientFacts,
                    liveliness: current.liveliness,
                    quiet: self.mascotMotion?.quiet ?? true,
                    busy: self.chat.busy || self.chat.activity != .idle || self.bubbles.isShowingTranslation,
                    inputActive: !self.chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    recording: self.mascotMenu?.isVoiceActive ?? false,
                    reminderPending: self.bubbles.hasReminderActivity
                )
            },
            present: { [weak self] fact in self?.presentAmbientFact(fact) ?? false }
        )
        factRuntime = runtime
        factCatalogID = pack.manifest.id
        factCatalogCount = pack.facts.count
        runtime.start()
        Task { [weak self] in
            guard let self else { return }
            let name = await self.tools.resolvedAddress()
            self.factAddress = name
        }
    }

    private func presentAmbientFact(_ fact: AmbientFact) -> Bool {
        guard let pack = characterPack, tools.settings?.ambientFacts == true else { return false }
        let text = PhraseSelector.chooseFact(book: pack.phrases, fact: fact, userName: factAddress)
        return bubbles.showFact(fact, text: text)
    }

    private func previewPhrase() {
        guard let pack = characterPack else { return }
        Task { [weak self] in
            guard let self else { return }
            let name = await tools.resolvedAddress()
            let phrase = PhraseSelector.choose(book: pack.phrases, event: "idle", emotion: "neutral", userName: name)
                ?? "Я на месте."
            bubbles.showIdle(phrase)
        }
    }

    private func considerPhrase(cpu: Double?) {
        guard !bubbles.isShowingTranslation else { return }
        guard let pack = characterPack, let settings = tools.settings else { return }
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
        Task { [weak self] in
            guard let self else { return }
            let name = await tools.resolvedAddress()
            guard let phrase = PhraseSelector.choose(book: pack.phrases, event: event,
                                                      emotion: event == "cpu_high" ? "irritated" : "neutral",
                                                      userName: name) else { return }
            bubbles.showIdle(phrase)
        }
    }

    private func presentReminderWake(_ wake: ReminderWake) {
        if (wake.reason == .launch || wake.reason == .wake), wake.pending.count > 1 {
            Task { [weak self] in await self?.enqueueReminderGroup(wake) }
        } else {
            Task { [weak self] in await self?.enqueueReminderEvents(wake.pending) }
        }
    }

    private func enqueueReminderEvents(_ occurrences: [ReminderOccurrence]) async {
        var seen = Set<UUID>()
        for occurrence in occurrences {
            guard seen.insert(occurrence.id).inserted,
                  let item = try? await tools.reminders.item(itemID: occurrence.itemID) else { continue }
            let urgency = ReminderPlanner.urgency(dueAt: item.dueAt, isAllDay: item.isAllDay, now: Date())
            reminderEventKinds[occurrence.id.uuidString] = occurrence.kind
            reminderSoundKeys[occurrence.id.uuidString] =
                "\(occurrence.id.uuidString):\(occurrence.fireAt.timeIntervalSinceReferenceDate)"
            let event = BubbleEvent(
                id: occurrence.id.uuidString, kind: .reminder,
                title: "Напоминание", text: item.title, detail: "",
                canOpen: true, actions: [.acknowledge], groupKey: "reminders",
                contextID: item.id.uuidString, revision: item.revision,
                priority: occurrence.kind == .due ? urgency.priority : max(60, urgency.priority - 2),
                autoDismissSeconds: nil
            )
            bubbles.enqueue(event)
        }
    }

    private func enqueueReminderGroup(_ wake: ReminderWake) async {
        var items: [ReminderItem] = []
        for occurrence in wake.pending {
            guard let item = try? await tools.reminders.item(itemID: occurrence.itemID),
                  !items.contains(where: { $0.id == item.id }) else { continue }
            items.append(item)
        }
        guard !items.isEmpty else { return }
        let id = "reminder-group:\(UUID().uuidString)"
        reminderGroupOccurrences[id] = wake.pending.map(\.id)
        reminderGroupKinds[id] = wake.pending.contains { $0.kind == .due } ? .due : .early
        reminderSoundKeys[id] = "group:\(id)"
        let event = BubbleEvent(
            id: id, kind: .reminder, title: "Пропущенные напоминания",
            text: "\(items.count)", detail: "",
            canOpen: true, actions: [.acknowledge], groupKey: "reminders",
            priority: 68, autoDismissSeconds: nil
        )
        bubbles.enqueue(event)
    }

    @discardableResult
    private func presentTaskNotice(_ notice: TaskNotice) -> Bool {
        let date = notice.dates.last ?? tools.tasks.today()
        let title = switch notice.kind {
        case .morning: "Задачи на сегодня"
        case .review: "Проверка задач"
        case .missed: "Неотмеченные задачи"
        }
        let detail = notice.tasks.prefix(3).map { "\($0.order). \($0.title)" }.joined(separator: "\n")
        let event = BubbleEvent(
            id: "task-notice:\(notice.kind.rawValue):\(date)", kind: .requestedResult,
            title: title, text: notice.message, detail: detail,
            canOpen: true, actions: [], groupKey: "tasks", contextID: date,
            priority: 80, autoDismissSeconds: 10
        )
        return bubbles.enqueue(event)
    }

    private func playReminderSoundIfNeeded(eventID: String) {
        let key = reminderSoundKeys[eventID] ?? eventID
        guard !playedReminderSounds.contains(key),
              tools.settings?.planning.soundEnabled ?? true else { return }
        playedReminderSounds.insert(key)
        reminderSound.play()
    }

    private func reminderDueText(_ item: ReminderItem) -> String {
        let zone = TimeZone(identifier: item.timeZoneID) ?? .current
        if item.isAllDay, let date = item.allDayDate {
            return "\(date), \(item.timeZoneID)"
        }
        return "\(ReminderDate.localDateTime(item.dueAt, timeZone: zone)), \(item.timeZoneID)"
    }

    private func displayAreas() -> [DisplayArea] {
        NSScreen.screens.map { DisplayArea(id: screenID($0), workArea: $0.visibleFrame) }
    }

    private func screenID(_ screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class ObsidianSettingsBox: @unchecked Sendable {
    var value: ObsidianSettings?
}

final class PlanningHoursBox: @unchecked Sendable {
    var morning = 12
    var review = 23
}
