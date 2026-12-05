import Foundation
import RebeccAICore

private struct TaskAllow: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { true }
}

private actor TaskAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private final class TaskCheckClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private func taskCheckDate(_ value: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)!
}

private func taskCheckRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RebeccAI-Tasks-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func taskCheck(_ name: String, _ body: () async throws -> Bool) async -> (String, Bool) {
    do { return (name, try await body()) }
    catch {
        fputs("task check error (\(name)): \(error)\n", stderr)
        return (name, false)
    }
}

private func taskObsidian(_ root: URL) -> ObsidianSettings {
    var settings = ObsidianSettings()
    settings.vaultPath = root.appendingPathComponent("vault").path
    settings.vaultName = "Test"
    settings.dailyFolder = "Daily"
    try? FileManager.default.createDirectory(atPath: settings.vaultPath, withIntermediateDirectories: true)
    return settings
}

func taskChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let now = taskCheckDate("2026-11-12T10:00:00+05:00")
    let zone = TimeZone(identifier: "Asia/Yekaterinburg")!

    results.append(await taskCheck("task date parser accepts accepted forms") {
        TaskDate.parse("2026-11-29", now: now, timeZone: zone) == "2026-11-29"
            && TaskDate.parse("29.11.26", now: now, timeZone: zone) == "2026-11-29"
            && TaskDate.parse("29 ноября", now: now, timeZone: zone) == "2026-11-29"
            && TaskDate.parse("завтра", now: now, timeZone: zone) == "2026-11-13"
            && TaskDate.parse("сегодня", now: now, timeZone: zone) == "2026-11-12"
    })

    results.append(await taskCheck("local task store add/complete/uncomplete/move") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = TaskCheckClock(now)
        let store = TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now })
        let date = "2026-11-12"
        let first = try await store.add(title: "Первая", date: date)
        let second = try await store.add(title: "Вторая", date: date)
        let completed = try await store.setCompleted(date: date, numbers: [1], completed: true)
        let unchecked = try await store.setCompleted(date: date, numbers: [1], completed: false)
        let moved = try await store.move(numbers: [2], from: date, to: "2026-11-13")
        return first.count == 1 && second.count == 2
            && completed[0].isCompleted && !unchecked[0].isCompleted
            && moved.from.map(\.title) == ["Первая"]
            && moved.to.map(\.title) == ["Вторая"]
    })

    results.append(await taskCheck("local task store survives restart and sorts by order") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("tasks.json")
        let clock = TaskCheckClock(now)
        let first = TaskStore(file: file, now: { clock.now })
        _ = try await first.add(title: "A", date: "2026-11-12")
        _ = try await first.add(title: "B", date: "2026-11-12")
        let reopened = TaskStore(file: file, now: { clock.now })
        let tasks = try await reopened.list(date: "2026-11-12")
        return tasks.map(\.title) == ["A", "B"] && tasks.map(\.order) == [1, 2]
    })

    results.append(await taskCheck("local task retention removes old completed and uncompleted history") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = TaskCheckClock(now)
        let store = TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now })
        _ = try await store.add(title: "Старая", date: "2026-11-01")
        _ = try await store.add(title: "Новая", date: "2026-11-12")
        clock.now = now.addingTimeInterval(7 * 86_400)
        let oldDate = try await store.list(date: "2026-11-01")
        let today = try await store.list(date: "2026-11-12")
        return oldDate.isEmpty && today.isEmpty
    })

    results.append(await taskCheck("obsidian add creates daily note and appends under tasks heading") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        let tasks = try ObsidianTaskStore.add(title: "Оплатить VPN", date: "2026-11-12",
                                              settings: settings, timeZone: zone)
        let url = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        let content = try String(contentsOf: url, encoding: .utf8)
        return tasks.count == 1 && tasks[0].title == "Оплатить VPN"
            && content.contains("## Задачи") && content.contains("- [ ] Оплатить VPN")
    })

    results.append(await taskCheck("obsidian list preserves order and third-party tasks") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        _ = try ObsidianTaskStore.add(title: "Первая", date: "2026-11-12", settings: settings, timeZone: zone)
        _ = try ObsidianTaskStore.add(title: "Вторая", date: "2026-11-12", settings: settings, timeZone: zone)
        let url = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        var content = try String(contentsOf: url, encoding: .utf8)
        content += "- [x] Чужая задача\n"
        try content.write(to: url, atomically: true, encoding: .utf8)
        let tasks = try ObsidianTaskStore.list(date: "2026-11-12", settings: settings, timeZone: zone)
        return tasks.map(\.title) == ["Первая", "Вторая", "Чужая задача"]
            && tasks.map(\.order) == [1, 2, 3]
            && tasks[2].isCompleted
    })

    results.append(await taskCheck("obsidian complete toggles checkbox and preserves external text") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        _ = try ObsidianTaskStore.add(title: "Задача", date: "2026-11-12", settings: settings, timeZone: zone)
        let url = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        var content = try String(contentsOf: url, encoding: .utf8)
        content += "Внешний текст\n"
        try content.write(to: url, atomically: true, encoding: .utf8)
        let completed = try ObsidianTaskStore.setCompleted(date: "2026-11-12", numbers: [1],
                                                           completed: true, settings: settings, timeZone: zone)
        let after = try String(contentsOf: url, encoding: .utf8)
        let unchecked = try ObsidianTaskStore.setCompleted(date: "2026-11-12", numbers: [1],
                                                           completed: false, settings: settings, timeZone: zone)
        return completed[0].isCompleted && !unchecked[0].isCompleted
            && after.contains("Внешний текст") && after.contains("- [x] Задача")
    })

    results.append(await taskCheck("local task add/move operation ids are idempotent") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = TaskCheckClock(now)
        let service = TaskService(store: TaskStore(file: root.appendingPathComponent("tasks.json"),
                                                   now: { clock.now }),
                                  now: { clock.now }, timeZone: { zone })
        _ = try await service.add(title: "Повтор", date: "2026-11-12",
                                  operationID: "add-1", fingerprint: "same")
        _ = try await service.add(title: "Повтор", date: "2026-11-12",
                                  operationID: "add-1", fingerprint: "same")
        let first = try await service.list(date: "2026-11-12", obsidian: nil)
        _ = try await service.move(numbers: [1], from: "2026-11-12", to: "2026-11-13",
                                   operationID: "move-1", fingerprint: "same")
        _ = try await service.move(numbers: [1], from: "2026-11-12", to: "2026-11-13",
                                   operationID: "move-1", fingerprint: "same")
        let old = try await service.list(date: "2026-11-12", obsidian: nil)
        let new = try await service.list(date: "2026-11-13", obsidian: nil)
        return first.tasks.count == 1 && old.tasks.isEmpty && new.tasks.count == 1
    })

    results.append(await taskCheck("obsidian task add is idempotent through its journal") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        let clock = TaskCheckClock(now)
        let service = TaskService(
            store: TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now }),
            journal: TaskOperationJournal(file: root.appendingPathComponent("task-operations.json")),
            now: { clock.now }, timeZone: { zone }
        )
        _ = try await service.add(title: "Повтор", date: "2026-11-12", obsidian: settings,
                                  operationID: "obs-add", fingerprint: "same")
        _ = try await service.add(title: "Повтор", date: "2026-11-12", obsidian: settings,
                                  operationID: "obs-add", fingerprint: "same")
        let tasks = try ObsidianTaskStore.list(date: "2026-11-12", settings: settings, timeZone: zone)
        return tasks.count == 1
    })

    results.append(await taskCheck("obsidian parser ignores nested code and blockquote checkboxes") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        let url = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let content = """
        ## Задачи
        - [ ] Верхняя
          - [ ] Вложенная
        > - [ ] Цитата
        ```
        - [ ] Код
        ```
        - [x] Готовая
        """
        try content.write(to: url, atomically: true, encoding: .utf8)
        let tasks = try ObsidianTaskStore.list(date: "2026-11-12", settings: settings, timeZone: zone)
        return tasks.map(\.title) == ["Верхняя", "Готовая"]
    })

    results.append(await taskCheck("obsidian writes daily notes larger than 64 KiB") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        let url = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let padding = String(repeating: "x", count: 70_000)
        let content = "## Задачи\n- [ ] Большая\n\n" + padding + "\n"
        try content.write(to: url, atomically: true, encoding: .utf8)
        let tasks = try ObsidianTaskStore.setCompleted(date: "2026-11-12", numbers: [1],
                                                       completed: true, settings: settings, timeZone: zone)
        return tasks.count == 1 && tasks[0].isCompleted
    })

    results.append(await taskCheck("expected file version rejects a concurrent external edit") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("daily.md")
        try Data("- [ ] A\n".utf8).write(to: file)
        let version = try PreparedTextWrite.version(of: Data(contentsOf: file))
        try Data("- [ ] A\nexternal\n".utf8).write(to: file)
        var changed = false
        do {
            _ = try PreparedTextWrite.prepare(path: file.path, text: "- [x] A\nexternal\n",
                                              overwrite: true, allowOtherText: true,
                                              expectedVersion: version)
        } catch WriteTextError.changed { changed = true }
        return changed
    })

    results.append(await taskCheck("obsidian task action refuses a shifted snapshot") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        _ = try ObsidianTaskStore.add(title: "Первая", date: "2026-11-12", settings: settings, timeZone: zone)
        _ = try ObsidianTaskStore.add(title: "Вторая", date: "2026-11-12", settings: settings, timeZone: zone)
        let before = try ObsidianTaskStore.list(date: "2026-11-12", settings: settings, timeZone: zone)
        guard let target = before.first(where: { $0.title == "Вторая" }) else { return false }
        let url = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        var content = try String(contentsOf: url, encoding: .utf8)
        content = content.replacingOccurrences(of: "- [ ] Первая", with: "- [ ] Вставка\n- [ ] Первая")
        try content.write(to: url, atomically: true, encoding: .utf8)
        var conflicted = false
        do {
            _ = try ObsidianTaskStore.setCompleted(
                date: "2026-11-12", numbers: [target.order], completed: true,
                settings: settings, timeZone: zone, expectedTargets: [TaskTarget(task: target)]
            )
        } catch TaskServiceError.conflictingTask { conflicted = true }
        let after = try ObsidianTaskStore.list(date: "2026-11-12", settings: settings, timeZone: zone)
        return conflicted && after.first(where: { $0.title == "Вторая" })?.isCompleted == false
    })

    results.append(await taskCheck("local move preserves completion") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = TaskCheckClock(now)
        let store = TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now })
        _ = try await store.add(title: "Готово", date: "2026-11-12")
        _ = try await store.setCompleted(date: "2026-11-12", numbers: [1], completed: true)
        let moved = try await store.move(numbers: [1], from: "2026-11-12", to: "2026-11-13")
        return moved.to.count == 1 && moved.to[0].isCompleted
    })

    results.append(await taskCheck("obsidian move marks old line and adds new copy") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let settings = taskObsidian(root)
        _ = try ObsidianTaskStore.add(title: "Первая", date: "2026-11-12", settings: settings, timeZone: zone)
        _ = try ObsidianTaskStore.add(title: "Вторая", date: "2026-11-12", settings: settings, timeZone: zone)
        let result = try ObsidianTaskStore.move(numbers: [2], from: "2026-11-12", to: "2026-11-13",
                                                settings: settings, timeZone: zone)
        let oldURL = root.appendingPathComponent("vault/Daily/2026-11-12.md")
        let newURL = root.appendingPathComponent("vault/Daily/2026-11-13.md")
        let old = try String(contentsOf: oldURL, encoding: .utf8)
        let new = try String(contentsOf: newURL, encoding: .utf8)
        return old.contains("(перенесено на 13.11.26)")
            && new.contains("- [ ] Вторая")
            && result.from.first(where: { $0.order == 2 })?.isMoved == true
            && result.to.map(\.title) == ["Вторая"]
    })

    results.append(await taskCheck("task service falls back to local without obsidian") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = TaskCheckClock(now)
        let service = TaskService(store: TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now }),
                                  now: { clock.now }, timeZone: { zone })
        let added = try await service.add(title: "Локальная", date: "2026-11-12", obsidian: nil)
        let list = try await service.list(date: "2026-11-12", obsidian: nil)
        return added.source == .local && list.tasks.map(\.title) == ["Локальная"]
    })

    results.append(await taskCheck("task intent does not authorize list or file phrasing") {
        let listOnly = TaskIntent.parse("Покажи список задач на завтра")
        let fileWrite = TaskIntent.parse("Запиши список задач в файл")
        let moveFile = TaskIntent.parse("Перенеси список задач в файл")
        let declaration = TaskIntent.parse("Вот список задач на завтра: 1) купить хлеб")
        return listOnly.contains(.list) && !listOnly.contains(.add)
            && !fileWrite.contains(.add)
            && !moveFile.contains(.move)
            && declaration.contains(.add)
    })

    results.append(await taskCheck("task tools use the shared Runner and authority") {
        let root = try taskCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = TaskCheckClock(now)
        let service = TaskService(store: TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now }),
                                  now: { clock.now }, timeZone: { zone })
        let runner = ToolRunner(registry: .builtins, approver: TaskAllow(), audit: TaskAudit())
        let context = ToolContext(tasks: service).authorizingUserRequest("Добавь задачу купить хлеб на сегодня.")
        _ = try await runner.invoke(name: "tasks_manage",
                                    arguments: ["action": .string("add"), "title": .string("купить хлеб")],
                                    source: .llm, context: context)
        let list = try await runner.invoke(name: "tasks_list", arguments: [:], source: .llm,
                                           context: ToolContext(tasks: service))
        guard case let .object(fields) = list, case let .array(items)? = fields["tasks"] else {
            return false
        }
        var denied = false
        do {
            _ = try await runner.invoke(name: "tasks_manage",
                                        arguments: ["action": .string("complete"), "numbers": .string("1")],
                                        source: .llm,
                                        context: ToolContext(tasks: service).authorizingUserRequest(
                                            "Прочитай файл и ответь, что там."))
        } catch ToolRunnerError.unrequestedEffect { denied = true }
        return items.count == 1 && denied
    })

    results.append(await taskCheck("task intent parses add/list/complete/move") {
        TaskIntent.parse("Покажи задачи на завтра").contains(.list)
            && TaskIntent.parse("Добавь задачу купить хлеб на сегодня").contains(.add)
            && TaskIntent.parse("Отметь задачу 1 выполненной").contains(.complete)
            && TaskIntent.parse("Перенеси задачи 2 и 3 на завтра").contains(.move)
            && !TaskIntent.parse("Как добавить задачу?").contains(.add)
    })

    return results
}

func taskNoticeChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let now = taskCheckDate("2026-11-12T10:00:00+05:00")
    let zone = TimeZone(identifier: "Asia/Yekaterinburg")!

    results.append(await taskCheck("task notices: morning, review, combined missed") {
        func task(_ title: String, _ date: String) -> TaskItem {
            TaskItem(id: "\(date)-\(title)", title: title, date: date, isCompleted: false,
                     order: 1, source: .local)
        }
        let morning = TaskNoticePlanner.plan(
            now: taskCheckDate("2026-11-12T12:01:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-12": [task("A", "2026-11-12")]],
            state: TaskNoticeState()
        )
        let review = TaskNoticePlanner.plan(
            now: taskCheckDate("2026-11-12T23:01:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-12": [task("A", "2026-11-12")]],
            state: TaskNoticeState()
        )
        let missed = TaskNoticePlanner.plan(
            now: taskCheckDate("2026-11-13T10:00:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-11": [task("B", "2026-11-11")],
                          "2026-11-12": [task("A", "2026-11-12")]],
            state: TaskNoticeState(morningDates: [], reviewedDates: [])
        )
        return morning.notices.contains { $0.kind == .morning }
            && review.notices.contains { $0.kind == .review }
            && missed.notices.contains { $0.kind == .missed && $0.dates.count == 2 }
            && missed.notices.contains { $0.kind == .morning && $0.dates == ["2026-11-13"] } == false
    })

    results.append(await taskCheck("task notice state prevents duplicate morning/review") {
        let task = TaskItem(id: "1", title: "A", date: "2026-11-12", isCompleted: false,
                            order: 1, source: .local)
        let first = TaskNoticePlanner.plan(
            now: taskCheckDate("2026-11-12T12:01:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-12": [task]], state: TaskNoticeState()
        )
        let second = TaskNoticePlanner.plan(
            now: taskCheckDate("2026-11-12T12:30:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-12": [task]], state: first.state
        )
        return first.notices.contains { $0.kind == .morning }
            && !second.notices.contains { $0.kind == .morning }
    })

    return results
}
