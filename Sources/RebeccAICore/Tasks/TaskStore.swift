import Darwin
import Foundation

public struct LocalTaskRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var date: String
    public var isCompleted: Bool
    public var order: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?

    public init(id: UUID = UUID(), title: String, date: String, isCompleted: Bool = false,
                order: Int, createdAt: Date, updatedAt: Date? = nil, completedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.date = date
        self.isCompleted = isCompleted
        self.order = order
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.completedAt = completedAt
    }
}

public struct TaskSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var schemaVersion: Int
    public var revision: Int
    public var tasks: [LocalTaskRecord]
    public var operations: [TaskOperationRecord]?

    public init(schemaVersion: Int = Self.currentVersion, revision: Int = 0,
                tasks: [LocalTaskRecord] = [], operations: [TaskOperationRecord]? = []) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.tasks = tasks
        self.operations = operations
    }
}

public enum TaskStoreError: Error, LocalizedError, Equatable {
    case corrupt
    case unsupportedVersion(Int)
    case limitExceeded
    case notFound
    case conflict
    case lockFailed
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .corrupt: "Файл задач повреждён; он не изменён."
        case .unsupportedVersion(let value): "Неподдерживаемая версия задач: \(value)."
        case .limitExceeded: "Достигнут предел задач."
        case .notFound: "Задача не найдена."
        case .conflict: "Задача уже изменена; обнови список."
        case .lockFailed: "Не удалось получить доступ к файлу задач."
        case .unavailable(let reason): "Задачи недоступны: \(reason)"
        }
    }
}

/// Local fallback when Obsidian is not configured. Obsidian is the source of
/// truth whenever it is available; this store is not used as a competing copy.
public actor TaskStore {
    public static let maxTasks = 5_000
    public static let maxFileBytes = 2 * 1024 * 1024
    public static let retentionDays = 7

    private let file: URL
    private let now: @Sendable () -> Date

    public init(file: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.file = file
        self.now = now
    }

    public func load() throws -> TaskSnapshot {
        try locked { try read() }
    }

    public func list(date: String) throws -> [TaskItem] {
        try locked {
            var snapshot = try read()
            let cleaned = cleanupRecords(in: &snapshot, now: now())
            if cleaned { try commit(&snapshot) }
            return items(in: snapshot, date: date)
        }
    }

    @discardableResult
    public func add(title: String, date: String, operationID: String? = nil,
                    fingerprint: String = "") throws -> [TaskItem] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TaskStoreError.corrupt }
        guard TaskDate.valid(date) else { throw TaskStoreError.corrupt }
        return try locked {
            var snapshot = try read()
            _ = cleanupRecords(in: &snapshot, now: now())
            if try isReplay(snapshot: snapshot, operationID: operationID,
                            fingerprint: fingerprint, action: "add", date: date,
                            targetDate: nil) {
                return items(in: snapshot, date: date)
            }
            guard snapshot.tasks.count < Self.maxTasks else { throw TaskStoreError.limitExceeded }
            let order = (snapshot.tasks.filter { $0.date == date }.map(\.order).max() ?? 0) + 1
            let timestamp = now()
            snapshot.tasks.append(LocalTaskRecord(title: trimmed, date: date, order: order,
                                                 createdAt: timestamp))
            recordOperation(operationID: operationID, fingerprint: fingerprint, action: "add",
                            date: date, targetDate: nil, snapshot: &snapshot)
            try commit(&snapshot)
            return items(in: snapshot, date: date)
        }
    }

    @discardableResult
    public func setCompleted(date: String, numbers: [Int], completed: Bool,
                             expectedTargets: [TaskTarget] = []) throws -> [TaskItem] {
        return try locked {
            var snapshot = try read()
            _ = cleanupRecords(in: &snapshot, now: now())
            let selected = try select(numbers: numbers, date: date, in: snapshot,
                                      expectedTargets: expectedTargets)
            let timestamp = now()
            for index in snapshot.tasks.indices where selected.contains(snapshot.tasks[index].id) {
                snapshot.tasks[index].isCompleted = completed
                snapshot.tasks[index].updatedAt = timestamp
                snapshot.tasks[index].completedAt = completed ? timestamp : nil
            }
            try commit(&snapshot)
            return items(in: snapshot, date: date)
        }
    }

    @discardableResult
    public func move(numbers: [Int], from: String, to: String,
                     expectedTargets: [TaskTarget] = [], operationID: String? = nil,
                     fingerprint: String = "") throws -> (from: [TaskItem], to: [TaskItem]) {
        guard from != to, TaskDate.valid(from), TaskDate.valid(to) else {
            throw TaskStoreError.corrupt
        }
        return try locked {
            var snapshot = try read()
            _ = cleanupRecords(in: &snapshot, now: now())
            if try isReplay(snapshot: snapshot, operationID: operationID,
                            fingerprint: fingerprint, action: "move", date: from,
                            targetDate: to) {
                return (items(in: snapshot, date: from), items(in: snapshot, date: to))
            }
            let selected = try select(numbers: numbers, date: from, in: snapshot,
                                      expectedTargets: expectedTargets)
            let timestamp = now()
            let movedRecords = snapshot.tasks.filter { selected.contains($0.id) }
            snapshot.tasks.removeAll { selected.contains($0.id) }
            var nextOrder = (snapshot.tasks.filter { $0.date == to }.map(\.order).max() ?? 0) + 1
            for record in movedRecords {
                snapshot.tasks.append(LocalTaskRecord(
                    title: record.title, date: to, isCompleted: record.isCompleted,
                    order: nextOrder, createdAt: record.createdAt, updatedAt: timestamp,
                    completedAt: record.completedAt
                ))
                nextOrder += 1
            }
            recordOperation(operationID: operationID, fingerprint: fingerprint, action: "move",
                            date: from, targetDate: to, snapshot: &snapshot)
            try commit(&snapshot)
            return (items(in: snapshot, date: from), items(in: snapshot, date: to))
        }
    }

    public func cleanup(now timestamp: Date? = nil) throws {
        try locked {
            var snapshot = try read()
            if cleanupRecords(in: &snapshot, now: timestamp ?? now()) {
                try commit(&snapshot)
            }
        }
    }

    private func isReplay(snapshot: TaskSnapshot, operationID: String?, fingerprint: String,
                          action: String, date: String, targetDate: String?) throws -> Bool {
        guard let operationID, !operationID.isEmpty else { return false }
        guard let existing = snapshot.operations?.first(where: { $0.operationID == operationID }) else {
            return false
        }
        guard existing.fingerprint == fingerprint, existing.action == action,
              existing.date == date, existing.targetDate == targetDate else {
            throw TaskStoreError.conflict
        }
        return true
    }

    private func recordOperation(operationID: String?, fingerprint: String, action: String,
                                 date: String, targetDate: String?,
                                 snapshot: inout TaskSnapshot) {
        guard let operationID, !operationID.isEmpty, !fingerprint.isEmpty else { return }
        var operations = snapshot.operations ?? []
        operations.append(TaskOperationRecord(operationID: operationID, fingerprint: fingerprint,
                                              action: action, date: date, targetDate: targetDate))
        if operations.count > 256 { operations.removeFirst(operations.count - 256) }
        snapshot.operations = operations
    }

    private func select(numbers: [Int], date: String, in snapshot: TaskSnapshot,
                        expectedTargets: [TaskTarget]) throws -> Set<UUID> {
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 > 0 }) else {
            throw TaskStoreError.notFound
        }
        let tasks = items(in: snapshot, date: date)
        var selected = Set<UUID>()
        for number in Set(numbers) {
            guard number <= tasks.count else { throw TaskStoreError.notFound }
            let task = tasks[number - 1]
            if let expected = expectedTargets.first(where: { $0.number == number }),
               expected.title != task.title {
                throw TaskStoreError.conflict
            }
            guard let uuid = UUID(uuidString: task.id) else { throw TaskStoreError.notFound }
            selected.insert(uuid)
        }
        return selected
    }

    private func items(in snapshot: TaskSnapshot, date: String) -> [TaskItem] {
        snapshot.tasks.filter { $0.date == date }.sorted { $0.order < $1.order }.enumerated().map { index, record in
            TaskItem(id: record.id.uuidString, title: record.title, date: record.date,
                     isCompleted: record.isCompleted, order: index + 1, source: .local,
                     isMoved: false, createdAt: record.createdAt, completedAt: record.completedAt,
                     lineNumber: nil)
        }
    }

    private func cleanupRecords(in snapshot: inout TaskSnapshot, now timestamp: Date) -> Bool {
        let cutoff = timestamp.addingTimeInterval(-TimeInterval(Self.retentionDays * 86_400))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let before = snapshot.tasks.count
        snapshot.tasks.removeAll { record in
            if record.isCompleted {
                return (record.completedAt ?? record.updatedAt) < cutoff
            }
            guard let start = TaskDate.startOfDay(record.date, timeZone: .current) else { return false }
            return start <= cutoff
        }
        return snapshot.tasks.count != before
    }

    private func read() throws -> TaskSnapshot {
        guard FileManager.default.fileExists(atPath: file.path) else { return TaskSnapshot() }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard let size = attributes[.size] as? NSNumber, size.uint64Value <= UInt64(Self.maxFileBytes) else {
                throw TaskStoreError.corrupt
            }
            let data = try Data(contentsOf: file)
            struct Version: Decodable { let schemaVersion: Int }
            guard let version = try? JSONDecoder().decode(Version.self, from: data) else {
                throw TaskStoreError.corrupt
            }
            guard version.schemaVersion == TaskSnapshot.currentVersion else {
                throw TaskStoreError.unsupportedVersion(version.schemaVersion)
            }
            guard let snapshot = try? JSONDecoder().decode(TaskSnapshot.self, from: data) else {
                throw TaskStoreError.corrupt
            }
            guard snapshot.revision >= 0, snapshot.tasks.count <= Self.maxTasks,
                  Set(snapshot.tasks.map(\.id)).count == snapshot.tasks.count,
                  Set(snapshot.tasks.map { "\($0.date)#\($0.order)" }).count == snapshot.tasks.count,
                  snapshot.tasks.allSatisfy({ TaskDate.valid($0.date) && $0.order > 0
                      && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      && !$0.title.contains(where: \.isNewline) }) else {
                throw TaskStoreError.corrupt
            }
            return snapshot
        } catch let error as TaskStoreError {
            throw error
        } catch {
            throw TaskStoreError.unavailable(error.localizedDescription)
        }
    }

    private func commit(_ snapshot: inout TaskSnapshot) throws {
        guard snapshot.revision < Int.max else { throw TaskStoreError.limitExceeded }
        snapshot.revision += 1
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        guard data.count <= Self.maxFileBytes else { throw TaskStoreError.limitExceeded }
        let directory = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw TaskStoreError.unavailable(error.localizedDescription)
        }
        let temporary = directory.appendingPathComponent(".tasks-\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw TaskStoreError.unavailable(String(cString: strerror(errno))) }
        defer { _ = close(fd); _ = unlink(temporary.path) }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw TaskStoreError.unavailable(String(cString: strerror(errno))) }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw TaskStoreError.unavailable(String(cString: strerror(errno))) }
        guard rename(temporary.path, file.path) == 0 else {
            throw TaskStoreError.unavailable(String(cString: strerror(errno)))
        }
        let dirfd = open(file.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if dirfd >= 0 {
            _ = fsync(dirfd)
            _ = close(dirfd)
        }
    }

    private func locked<T>(_ body: () throws -> T) throws -> T {
        let directory = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw TaskStoreError.unavailable(error.localizedDescription)
        }
        let lockPath = file.path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw TaskStoreError.lockFailed }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw TaskStoreError.lockFailed }
        defer { _ = flock(fd, LOCK_UN) }
        return try body()
    }
}
