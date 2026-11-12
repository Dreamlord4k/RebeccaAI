import Foundation
import RebeccAICore

@main
struct ReminderListCheck {
    @MainActor
    static func main() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI-ReminderList-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = ISO8601DateFormatter().date(from: "2026-11-12T10:00:00+03:00")!
        let service = ReminderService(
            store: ReminderStore(file: root.appendingPathComponent("reminders.json")),
            now: { now }, timeZone: { TimeZone(identifier: "Europe/Moscow")! }
        )
        let active = try! await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-20T12:00:00+03:00", timeZone: "Europe/Moscow"))
        let done = try! await service.create(ReminderDraft(
            title: "Созвон", dueAt: "2026-11-21T12:00:00+03:00", timeZone: "Europe/Moscow"))
        _ = try! await service.complete(itemID: done.item.id, revision: 1)
        let model = ReminderListModel(service: service)
        await model.load()
        guard model.upcoming.map(\.id) == [active.item.id],
              model.archive.map(\.id) == [done.item.id],
              model.upcomingRange.contains("14") else {
            fputs("FAIL: reminder list initial state\n", stderr); exit(1)
        }
        await model.complete(active.item)
        guard model.upcoming.isEmpty, model.archive.count == 2 else {
            fputs("FAIL: reminder list complete\n", stderr); exit(1)
        }
        guard let archived = model.archive.first(where: { $0.id == done.item.id }) else {
            fputs("FAIL: reminder list archive target\n", stderr); exit(1)
        }
        await model.delete(archived)
        guard model.archive.count == 1 else {
            fputs("FAIL: reminder list explicit delete\n", stderr); exit(1)
        }
        print("PASS: reminder list model")
    }
}
