import Foundation
import RebeccAICore

@MainActor
final class ReminderListModel: ObservableObject {
    @Published var scope: ReminderListScope = .upcoming
    @Published var upcoming: [ReminderItem] = []
    @Published var archive: [ReminderItem] = []
    @Published var upcomingRange = ""
    @Published var archiveRange = ""
    @Published var error = ""
    @Published var busy = false

    private let service: ReminderService

    init(service: ReminderService) {
        self.service = service
    }

    var visible: [ReminderItem] { scope == .upcoming ? upcoming : archive }
    var rangeText: String { scope == .upcoming ? upcomingRange : archiveRange }

    func load() async {
        busy = true
        defer { busy = false }
        do {
            let upcomingResult = try await service.list(scope: .upcoming, limit: 50)
            let archiveResult = try await service.list(scope: .archive, limit: 50)
            upcoming = upcomingResult.items
            archive = archiveResult.items
            upcomingRange = upcomingResult.rangeText
            archiveRange = archiveResult.rangeText
            error = ""
        } catch let failure {
            error = failure.localizedDescription
        }
    }

    func complete(_ item: ReminderItem) async {
        await mutate {
            _ = try await service.complete(itemID: item.id, revision: item.revision)
        }
    }

    func cancel(_ item: ReminderItem) async {
        await mutate {
            _ = try await service.cancel(itemID: item.id, revision: item.revision)
        }
    }

    func delete(_ item: ReminderItem) async {
        await mutate {
            try await service.delete(itemID: item.id, revision: item.revision)
        }
    }

    private func mutate(_ operation: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await operation()
            error = ""
            let upcomingResult = try await service.list(scope: .upcoming, limit: 50)
            let archiveResult = try await service.list(scope: .archive, limit: 50)
            upcoming = upcomingResult.items
            archive = archiveResult.items
            upcomingRange = upcomingResult.rangeText
            archiveRange = archiveResult.rangeText
        } catch let failure {
            error = failure.localizedDescription
        }
    }
}
