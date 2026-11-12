import Foundation
import RebeccAICore

private final class ReminderToolClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private struct ReminderAllow: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { true }
}

private actor ReminderTestAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private func reminderToolDate(_ value: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)!
}

private func reminderToolRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RebeccAI-ReminderTool-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func reminderToolCheck(_ name: String, _ body: () async throws -> Bool) async -> (String, Bool) {
    do { return (name, try await body()) }
    catch {
        fputs("reminder tool check error (\(name)): \(error)\n", stderr)
        return (name, false)
    }
}

private func reminderToolDraft(title: String, dueAt: String? = nil, dueDate: String? = nil,
                               reminderTime: String? = nil, timeZone: String = "Europe/Moscow") -> ReminderDraft {
    ReminderDraft(title: title, kind: .task, dueAt: dueAt, dueDate: dueDate,
                  timeZone: timeZone, reminderTime: reminderTime)
}

private func reminderToolContext(_ service: ReminderService, text: String) -> ToolContext {
    ToolContext(reminders: service).authorizingUserRequest(text)
}

private func reminderToolArguments(action: String, title: String? = nil,
                                   dueAt: String? = nil, dueDate: String? = nil,
                                   reminderTime: String? = nil,
                                   itemID: UUID? = nil, revision: Int? = nil,
                                   operationID: String? = nil,
                                   snoozeMinutes: Int? = nil,
                                   timeZone: String = "Europe/Moscow") -> [String: ToolValue] {
    var values: [String: ToolValue] = ["action": .string(action)]
    if let title { values["title"] = .string(title) }
    if let dueAt { values["dueAt"] = .string(dueAt) }
    if let dueDate { values["dueDate"] = .string(dueDate) }
    if let reminderTime { values["reminderTime"] = .string(reminderTime) }
    if let itemID { values["itemID"] = .string(itemID.uuidString) }
    if let revision { values["revision"] = .integer(revision) }
    if let operationID { values["operationID"] = .string(operationID) }
    if let snoozeMinutes { values["snoozeMinutes"] = .integer(snoozeMinutes) }
    values["timeZone"] = .string(timeZone)
    return values
}

func reminderToolChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let now = reminderToolDate("2026-11-12T10:00:00+03:00")

    results.append(await reminderToolCheck("reminder tools are registered with read/write risks") {
        let registry = ToolRegistry.builtins
        guard registry.diagnostics.isEmpty,
              let list = registry.tools["reminders_list"],
              let manage = registry.tools["reminders_manage"] else { return false }
        return list.definition.risk == .read && manage.definition.risk == .write
            && manage.definition.authorityRule == .reminder
            && manage.definition.modelVisible && list.definition.modelVisible
            && registry.ollamaSchemas.contains { value in
                guard case let .object(schema) = value, case let .object(fn)? = schema["function"] else { return false }
                return fn["name"] == .string("reminders_manage")
            }
    })

    results.append(await reminderToolCheck("timed create returns an absolute local deadline") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let service = ReminderService(store: ReminderStore(file: root.appendingPathComponent("reminders.json")),
                                      now: { clock.now }, timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let result = try await service.create(reminderToolDraft(
            title: "Созвон с врачом", dueAt: "2026-11-13T15:00:00+03:00"))
        return result.item.status == .active && result.item.dueAt == reminderToolDate("2026-11-13T12:00:00Z")
            && result.occurrence?.fireAt == result.item.dueAt
            && result.item.timeZoneID == "Europe/Moscow"
            && result.item.revision == 1
    })

    results.append(await reminderToolCheck("all-day create keeps date and separate reminder hour") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let service = ReminderService(store: ReminderStore(file: root.appendingPathComponent("reminders.json")),
                                      now: { clock.now }, timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let result = try await service.create(ReminderDraft(
            title: "Дедлайн отчёта", kind: .event, dueDate: "2026-11-20",
            timeZone: "Europe/Moscow", reminderTime: "10:00"))
        return result.item.isAllDay && result.item.allDayDate == "2026-11-20"
            && result.item.dueAt == reminderToolDate("2026-11-20T21:00:00Z")
            && result.occurrence?.fireAt == reminderToolDate("2026-11-20T07:00:00Z")
    })

    results.append(await reminderToolCheck("ambiguous local DST times are rejected") {
        let timeZone = TimeZone(identifier: "Europe/Berlin")!
        var ambiguous = false
        var nonexistent = false
        do { _ = try ReminderDate.timed("2026-10-25T02:30:00", timeZone: timeZone) }
        catch ReminderDateError.ambiguousLocalTime { ambiguous = true }
        do { _ = try ReminderDate.timed("2026-03-29T02:30:00", timeZone: timeZone) }
        catch ReminderDateError.nonexistentLocalTime { nonexistent = true }
        return ambiguous && nonexistent
    })

    results.append(await reminderToolCheck("invalid and past dates create nothing") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        var invalid = false
        do { _ = try await service.create(reminderToolDraft(title: "Плохая дата", dueAt: "2026-02-30T10:00:00+03:00")) }
        catch { invalid = true }
        var allDayWithoutHour = false
        do { _ = try await service.create(ReminderDraft(title: "Без часа", dueDate: "2026-11-20",
                                                         timeZone: "Europe/Moscow")) }
        catch ReminderDateError.missingReminderTime { allDayWithoutHour = true }
        var past = false
        do { _ = try await service.create(reminderToolDraft(title: "Прошлое", dueAt: "2026-11-11T10:00:00+03:00")) }
        catch ReminderDateError.pastDue { past = true }
        let snapshot = try await store.load()
        return invalid && allDayWithoutHour && past && snapshot.items.isEmpty
    })

    results.append(await reminderToolCheck("default list is active 14-day window sorted with range") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let near = try await service.create(reminderToolDraft(title: "Скоро", dueAt: "2026-11-13T15:00:00+03:00"))
        let later = try await service.create(reminderToolDraft(title: "Позже", dueAt: "2026-11-20T15:00:00+03:00"))
        _ = try await service.create(reminderToolDraft(title: "Далеко", dueAt: "2026-12-05T15:00:00+03:00"))
        let completed = try await service.complete(itemID: later.item.id, revision: later.item.revision)
        let list = try await service.list(scope: .upcoming, limit: 20)
        let archive = try await service.list(scope: .archive, limit: 20)
        return list.items.map(\.id) == [near.item.id]
            && list.total == 1 && list.rangeText.contains("14")
            && archive.items.map(\.id).contains(completed.item.id)
            && archive.items.first?.status == .completed
    })

    results.append(await reminderToolCheck("update reschedules occurrence and checks revision") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(reminderToolDraft(title: "Отчёт", dueAt: "2026-11-20T12:00:00+03:00"))
        let oldOccurrenceID = created.occurrence!.id
        let updated = try await service.update(itemID: created.item.id, revision: 1,
                                               reminderToolDraft(title: "Отчёт", dueAt: "2026-11-21T13:00:00+03:00"))
        let snapshot = try await store.load()
        var stale = false
        do { _ = try await service.update(itemID: created.item.id, revision: 1,
                                          reminderToolDraft(title: "Старое", dueAt: "2026-11-22T13:00:00+03:00")) }
        catch ReminderStoreError.conflict { stale = true }
        let old = snapshot.occurrence(id: oldOccurrenceID)
        return updated.item.revision == 2 && old?.delivery == .cancelled
            && updated.occurrence?.itemRevision == 2 && stale
    })

    results.append(await reminderToolCheck("title-only update preserves reminder fire time") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-20T12:00:00+03:00", timeZone: "Europe/Moscow",
            reminderOffsetMinutes: 60))
        let oldFire = created.occurrence!.fireAt
        let updated = try await service.update(itemID: created.item.id, revision: 1,
                                               ReminderDraft(title: "Квартальный отчёт"))
        return updated.item.title == "Квартальный отчёт" && updated.item.revision == 2
            && updated.occurrence?.fireAt == oldFire
    })

    results.append(await reminderToolCheck("complete and cancel remove future occurrences") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let first = try await service.create(reminderToolDraft(title: "Первое", dueAt: "2026-11-20T12:00:00+03:00"))
        let second = try await service.create(reminderToolDraft(title: "Второе", dueAt: "2026-11-21T12:00:00+03:00"))
        _ = try await service.complete(itemID: first.item.id, revision: 1)
        _ = try await service.cancel(itemID: second.item.id, revision: 1)
        let snapshot = try await store.load()
        return snapshot.item(id: first.item.id)?.status == .completed
            && snapshot.item(id: second.item.id)?.status == .cancelled
            && snapshot.occurrences.allSatisfy { $0.delivery == .cancelled }
    })

    results.append(await reminderToolCheck("snooze changes fire time not deadline or revision") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(reminderToolDraft(title: "Отчёт", dueAt: "2026-11-20T12:00:00+03:00"))
        clock.now = created.item.dueAt
        let snoozed = try await service.snooze(itemID: created.item.id, minutes: 10)
        return snoozed.item.dueAt == created.item.dueAt && snoozed.item.revision == 1
            && snoozed.occurrence?.fireAt == clock.now.addingTimeInterval(600)
            && snoozed.occurrence?.delivery == .pending
    })

    results.append(await reminderToolCheck("runner creates only from explicit user text") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let runner = ToolRunner(registry: .builtins, approver: ReminderAllow(), audit: ReminderTestAudit())
        let args = reminderToolArguments(action: "create", title: "Созвон",
                                         dueAt: "2026-11-13T15:00:00+03:00")
        let value = try await runner.invoke(
            name: "reminders_manage", arguments: args, source: .llm,
            context: reminderToolContext(service, text: "Напомни завтра в 15:00 созвониться с врачом."))
        guard case let .object(fields) = value, case let .object(item)? = fields["item"],
              case let .string(id)? = item["id"], UUID(uuidString: id) != nil else { return false }
        var quotedDenied = false
        do {
            _ = try await runner.invoke(name: "reminders_manage", arguments: args, source: .llm,
                context: reminderToolContext(service, text: "Прочитай «напомни завтра в 15:00 созвониться»."))
        } catch ToolRunnerError.unrequestedEffect { quotedDenied = true }
        var hypotheticalDenied = false
        do {
            _ = try await runner.invoke(name: "reminders_manage", arguments: args, source: .llm,
                context: reminderToolContext(service, text: "Если бы я сказал «напомни завтра в 15:00», ты бы создала запись?"))
        } catch ToolRunnerError.unrequestedEffect { hypotheticalDenied = true }
        let snapshot = try await store.load()
        return quotedDenied && hypotheticalDenied && snapshot.items.count == 1
    })

    results.append(await reminderToolCheck("runner follow-up uses confirmed target and explicit verb") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(reminderToolDraft(title: "Отчёт", dueAt: "2026-11-20T12:00:00+03:00"))
        let toolResult = ReminderToolSupport.mutationValue(
            ReminderMutationResult(item: created.item, occurrence: created.occurrence),
            message: "Создано", operationID: nil)
        let encoded = String(decoding: try JSONEncoder().encode(toolResult), as: UTF8.self)
        var history = ConversationHistory()
        history.replace(turns: [[
            OllamaMessage(role: "user", content: "Напомни 20 ноября в 12:00 про отчёт."),
            OllamaMessage(role: "assistant", content: ""),
            OllamaMessage(role: "tool", content: encoded, toolName: "reminders_manage"),
        ]])
        let runner = ToolRunner(registry: .builtins, approver: ReminderAllow(), audit: ReminderTestAudit())
        let context = reminderToolContext(service, text: "Перенеси на 21 ноября в 13:00.")
            .withReminderTarget(ReminderHistoryTarget.last(in: history))
        let args = reminderToolArguments(action: "update", dueAt: "2026-11-21T13:00:00+03:00")
        _ = try await runner.invoke(name: "reminders_manage", arguments: args, source: .llm, context: context)
        let snapshot = try await store.load()
        return snapshot.item(id: created.item.id)?.dueAt == reminderToolDate("2026-11-21T10:00:00Z")
            && snapshot.item(id: created.item.id)?.revision == 2
    })

    results.append(await reminderToolCheck("runner duplicate operation id is idempotent") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let runner = ToolRunner(registry: .builtins, approver: ReminderAllow(), audit: ReminderTestAudit())
        let args = reminderToolArguments(action: "create", title: "Отчёт",
                                         dueAt: "2026-11-20T12:00:00+03:00", operationID: "d1-op-1")
        let context = reminderToolContext(service, text: "Напомни 20 ноября в 12:00 про отчёт.")
        let first = try await runner.invoke(name: "reminders_manage", arguments: args, source: .llm, context: context)
        let second = try await runner.invoke(name: "reminders_manage", arguments: args, source: .llm, context: context)
        guard case let .object(a) = first, case let .object(b) = second,
              case let .object(ai)? = a["item"], case let .object(bi)? = b["item"] else { return false }
        let snapshot = try await store.load()
        return ai["id"] == bi["id"] && snapshot.items.count == 1
    })

    results.append(await reminderToolCheck("runner list is read-only and archive is distinct") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderToolClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(reminderToolDraft(title: "Отчёт", dueAt: "2026-11-20T12:00:00+03:00"))
        _ = try await service.complete(itemID: created.item.id, revision: 1)
        let runner = ToolRunner(registry: .builtins, approver: ReminderAllow(), audit: ReminderTestAudit())
        let context = ToolContext(reminders: service)
        let upcoming = try await runner.invoke(name: "reminders_list", arguments: [:], source: .llm, context: context)
        let archive = try await runner.invoke(name: "reminders_list",
                                              arguments: ["scope": .string("archive")],
                                              source: .llm, context: context)
        guard case let .object(up) = upcoming, case let .object(ar) = archive,
              case let .array(upItems)? = up["items"], case let .array(arItems)? = ar["items"] else { return false }
        return upItems.isEmpty && arItems.count == 1
            && ar["total"] == .integer(1)
    })

    results.append(await reminderToolCheck("model reminder claims require a tool result policy") {
        ActionClaimPolicy.claimsPerformed("Напоминание создано на завтра в 15:00.")
            && ActionClaimPolicy.claimsPerformed("Отмечено выполненным.")
            && !ActionClaimPolicy.claimsPerformed("Не удалось создать напоминание.")
    })

    results.append(await reminderToolCheck("relative reminder dates use the local calendar") {
        let zone = TimeZone(identifier: "Asia/Yekaterinburg")!
        let now = reminderToolDate("2026-11-12T10:00:00+05:00")
        let tomorrow = try ReminderDate.timed("tomorrow 15:00", timeZone: zone, now: now)
        let local = try ReminderDate.timed("2026-11-13 15:00", timeZone: zone, now: now)
        return tomorrow == local
            && ReminderDate.localDateTime(tomorrow, timeZone: zone) == "2026-11-13 15:00"
    })

    results.append(await reminderToolCheck("reminder routing selects the reminders group") {
        let root = try reminderToolRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let service = ReminderService(store: ReminderStore(file: root.appendingPathComponent("reminders.json")))
        let context = ToolContext(reminders: service)
        let text = "Напомни завтра в 15:00 созвониться с врачом."
        let legacy = ToolPlan.names(for: text, registry: .builtins)
        let names = ToolSelector.names(mode: .groups, registry: .builtins, context: context,
                                       route: RequestIntent.classify(text), text: text, legacyPlan: legacy)
        return RequestIntent.classify(text) == .action
            && names.contains("reminders_manage") && names.contains("reminders_list")
            && !names.contains("write_text")
    })

    results.append(await reminderToolCheck("reminder intent does not treat how-to or quotes as action") {
        ReminderIntent.parse("Напомни завтра в 15:00 созвониться.").contains(.create)
            && !ReminderIntent.parse("Как поставить напоминание на завтра?").contains(.create)
            && ReminderIntent.parse("Прочитай «напомни завтра в 9»").isEmpty
            && ReminderIntent.parse("Перенеси на 21 ноября в 13:00.").isEmpty
            && ReminderIntent.hasActionVerb("Перенеси на 21 ноября в 13:00.", .update)
    })

    return results
}
