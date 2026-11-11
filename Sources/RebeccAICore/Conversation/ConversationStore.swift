import Foundation

/// Durable local conversation archive. The store keeps the user's full turns;
/// it is deliberately separate from the model prompt window.
public actor ConversationStore {
    public static let indexVersion = 1
    private let root: URL
    private let indexURL: URL
    private let sessionsURL: URL
    private let attachmentsURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(root: URL) {
        self.root = root
        self.indexURL = root.appendingPathComponent("index.json")
        self.sessionsURL = root.appendingPathComponent("sessions", isDirectory: true)
        self.attachmentsURL = root.appendingPathComponent("attachments", isDirectory: true)
    }

    public func prepare() throws {
        try ensureDirectories()
    }

    public func list() throws -> [ConversationIndexEntry] {
        try ensureDirectories()
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            return try rebuildIndex()
        }
        do {
            let data = try Data(contentsOf: indexURL)
            let file = try decoder.decode(IndexFile.self, from: data)
            guard file.schemaVersion == Self.indexVersion else {
                throw ConversationStoreError.unsupportedVersion(file.schemaVersion)
            }
            return file.entries.sorted { $0.updatedAt > $1.updatedAt }
        } catch let error as ConversationStoreError {
            throw error
        } catch {
            _ = try backup(indexURL)
            return try rebuildIndex()
        }
    }

    public func create(id: UUID = UUID(), title: String = "Новый чат",
                       now: Date = Date()) throws -> ConversationSessionRecord {
        try ensureDirectories()
        var session = ConversationSessionRecord(id: id, title: title, createdAt: now, updatedAt: now)
        while FileManager.default.fileExists(atPath: sessionURL(session.id).path) {
            session = ConversationSessionRecord(title: title, createdAt: now, updatedAt: now)
        }
        try write(session)
        try upsertIndex(entry: ConversationIndexEntry(session: session))
        return session
    }

    public func load(_ id: UUID) throws -> ConversationSessionRecord {
        try readSession(id)
    }

    public func loadBundle(_ id: UUID) throws -> ConversationBundle {
        let session = try readSession(id)
        var loaded: [UUID: ChatAttachment] = [:]
        var warnings: [String] = []
        let directory = attachmentDirectory(id)
        for turn in session.turns {
            for record in [turn.user] + turn.messages {
                for attachment in record.attachments {
                    guard loaded[attachment.id] == nil else { continue }
                    do {
                        loaded[attachment.id] = try loadAttachment(attachment, in: directory)
                    } catch {
                        warnings.append("Вложение «\(attachment.displayName)» недоступно: \(error.localizedDescription)")
                    }
                }
            }
        }
        return ConversationBundle(session: session, attachments: loaded, attachmentWarnings: warnings)
    }

    /// Persist a confirmed target before the next model step. Keep the turn
    /// revision unchanged so its in-flight finishTurn remains valid.
    public func recordTarget(sessionID: UUID, turnID: UUID, tool: String,
                             arguments: [String: ToolValue], result: ToolValue) throws -> ConversationTargetLedger {
        var session = try readSession(sessionID)
        guard session.turns.contains(where: { $0.id == turnID }) else { throw ConversationStoreError.notFound(turnID) }
        var ledger = session.targetLedger ?? ConversationTargetLedger()
        ledger.record(tool: tool, arguments: arguments, result: result, turnID: turnID)
        session.targetLedger = ledger
        try write(session)
        return ledger
    }

    @discardableResult
    public func beginTurn(sessionID: UUID, userText: String, attachments: [ChatAttachment],
                          expectedRevision: Int?, now: Date = Date()) throws -> ConversationSessionRecord {
        var session = try readSession(sessionID)
        try checkRevision(session, expected: expectedRevision)
        let records = try storeAttachments(attachments, sessionID: sessionID)
        let user = ConversationMessageRecord(role: "user", content: userText, attachments: records,
                                             hasAttachments: !attachments.isEmpty,
                                             attachmentTokenCost: AttachmentPolicy.estimatedTokens(attachments))
        if session.turns.isEmpty && session.title == "Новый чат" {
            session.title = ConversationTitle.make(from: userText)
        }
        session.turns.append(ConversationTurnRecord(createdAt: now, user: user, complete: false))
        session.updatedAt = now
        session.revision += 1
        try write(session)
        try upsertIndex(entry: ConversationIndexEntry(session: session))
        return session
    }

    @discardableResult
    public func finishTurn(sessionID: UUID, turnID: UUID, messages: [OllamaMessage],
                           expectedRevision: Int?, now: Date = Date()) throws -> ConversationSessionRecord {
        var session = try readSession(sessionID)
        try checkRevision(session, expected: expectedRevision)
        guard let index = session.turns.firstIndex(where: { $0.id == turnID }) else {
            throw ConversationStoreError.notFound(turnID)
        }
        var remaining = messages
        if remaining.first?.role == "user" { remaining.removeFirst() }
        var turn = session.turns[index]
        turn.messages = remaining.map { ConversationCodec.record(from: $0) }
        turn.complete = true
        session.turns[index] = turn
        session.updatedAt = now
        session.revision += 1
        try write(session)
        try upsertIndex(entry: ConversationIndexEntry(session: session))
        return session
    }

    @discardableResult
    public func save(_ session: ConversationSessionRecord, expectedRevision: Int?,
                     now: Date = Date()) throws -> ConversationSessionRecord {
        var updated = session
        let current: ConversationSessionRecord?
        if FileManager.default.fileExists(atPath: sessionURL(session.id).path) {
            current = try readSession(session.id)
        } else {
            current = nil
        }
        try checkRevision(current ?? updated, expected: expectedRevision)
        updated.updatedAt = now
        updated.revision = (current?.revision ?? 0) + 1
        updated.schemaVersion = ConversationSessionRecord.currentVersion
        try write(updated)
        try upsertIndex(entry: ConversationIndexEntry(session: updated))
        return updated
    }

    @discardableResult
    public func updateSummary(sessionID: UUID, summary: ConversationSummaryRecord,
                              summarizedTurnCount: Int, contextNotice: String?,
                              expectedRevision: Int, now: Date = Date()) throws -> ConversationSessionRecord {
        var session = try readSession(sessionID)
        try checkRevision(session, expected: expectedRevision)
        guard summarizedTurnCount >= 0, summarizedTurnCount <= session.turns.count else {
            throw ConversationStoreError.io("некорректное покрытие сводки")
        }
        session.summary = summary
        session.summarizedTurnCount = summarizedTurnCount
        session.contextNotice = contextNotice
        session.updatedAt = now
        session.revision += 1
        try write(session)
        try upsertIndex(entry: ConversationIndexEntry(session: session))
        return session
    }

    @discardableResult
    public func updateContextNotice(sessionID: UUID, notice: String?, expectedRevision: Int,
                                    now: Date = Date()) throws -> ConversationSessionRecord {
        var session = try readSession(sessionID)
        try checkRevision(session, expected: expectedRevision)
        session.contextNotice = notice
        session.updatedAt = now
        session.revision += 1
        try write(session)
        try upsertIndex(entry: ConversationIndexEntry(session: session))
        return session
    }

    public func delete(_ id: UUID) throws {
        let file = sessionURL(id)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw ConversationStoreError.notFound(id)
        }
        try FileManager.default.removeItem(at: file)
        let directory = attachmentDirectory(id)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        let entries = try currentEntries().filter { $0.id != id }
        try writeIndex(entries)
    }

    // MARK: - Files

    private func ensureDirectories() throws {
        do {
            for directory in [root, sessionsURL, attachmentsURL] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
        } catch {
            throw ConversationStoreError.io(error.localizedDescription)
        }
    }

    private func sessionURL(_ id: UUID) -> URL {
        sessionsURL.appendingPathComponent("\(id.uuidString).json")
    }

    private func attachmentDirectory(_ id: UUID) -> URL {
        attachmentsURL.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func readSession(_ id: UUID) throws -> ConversationSessionRecord {
        let file = sessionURL(id)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw ConversationStoreError.notFound(id)
        }
        do {
            let data = try Data(contentsOf: file)
            let session = try decoder.decode(ConversationSessionRecord.self, from: data)
            guard session.schemaVersion == ConversationSessionRecord.currentVersion else {
                throw ConversationStoreError.unsupportedVersion(session.schemaVersion)
            }
            guard session.id == id else { throw ConversationStoreError.corrupt(id, backup: file) }
            return session
        } catch let error as ConversationStoreError {
            throw error
        } catch {
            let backup = try backup(file)
            throw ConversationStoreError.corrupt(id, backup: backup)
        }
    }

    private func write(_ session: ConversationSessionRecord) throws {
        try ensureDirectories()
        do {
            let data = try encoder.encode(session)
            try data.write(to: sessionURL(session.id), options: .atomic)
        } catch {
            throw ConversationStoreError.io(error.localizedDescription)
        }
    }

    private func checkRevision(_ session: ConversationSessionRecord, expected: Int?) throws {
        if let expected, expected != session.revision {
            throw ConversationStoreError.conflict(expected: expected, actual: session.revision)
        }
    }

    private func storeAttachments(_ attachments: [ChatAttachment],
                                  sessionID: UUID) throws -> [ConversationAttachmentRecord] {
        guard !attachments.isEmpty else { return [] }
        do {
            try AttachmentPolicy.validateTotal(attachments)
        } catch {
            throw ConversationStoreError.invalidAttachment(error.localizedDescription)
        }
        let directory = attachmentDirectory(sessionID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var records: [ConversationAttachmentRecord] = []
        var created: [URL] = []
        do {
            for attachment in attachments {
                var dataFile: String?
                var textFile: String?
                switch attachment.kind {
                case .image, .audio:
                    guard let data = attachment.data else {
                        throw ConversationStoreError.invalidAttachment("нет данных «\(attachment.displayName)»")
                    }
                    let name = "data-\(attachment.id.uuidString).bin"
                    let url = directory.appendingPathComponent(name)
                    try data.write(to: url, options: .atomic)
                    created.append(url)
                    dataFile = name
                case .text:
                    guard let text = attachment.text else {
                        throw ConversationStoreError.invalidAttachment("нет текста «\(attachment.displayName)»")
                    }
                    let name = "text-\(attachment.id.uuidString).txt"
                    let url = directory.appendingPathComponent(name)
                    try Data(text.utf8).write(to: url, options: .atomic)
                    created.append(url)
                    textFile = name
                }
                records.append(ConversationAttachmentRecord(
                    id: attachment.id, kind: attachment.kind, displayName: attachment.displayName,
                    mimeType: attachment.mimeType, byteCount: attachment.byteCount,
                    durationSeconds: attachment.durationSeconds,
                    dataFileName: dataFile, textFileName: textFile
                ))
            }
            return records
        } catch {
            for url in created { try? FileManager.default.removeItem(at: url) }
            if let storeError = error as? ConversationStoreError { throw storeError }
            throw ConversationStoreError.io(error.localizedDescription)
        }
    }

    private func loadAttachment(_ record: ConversationAttachmentRecord,
                                in directory: URL) throws -> ChatAttachment {
        var data: Data?
        var text: String?
        if let name = record.dataFileName {
            guard safeFileName(name) else { throw ConversationStoreError.invalidAttachment("недопустимый путь") }
            data = try Data(contentsOf: directory.appendingPathComponent(name))
        }
        if let name = record.textFileName {
            guard safeFileName(name) else { throw ConversationStoreError.invalidAttachment("недопустимый путь") }
            text = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        }
        return ChatAttachment(id: record.id, kind: record.kind, displayName: record.displayName,
                              mimeType: record.mimeType, byteCount: record.byteCount,
                              data: data, text: text, durationSeconds: record.durationSeconds)
    }

    private func safeFileName(_ name: String) -> Bool {
        !name.isEmpty && name == URL(fileURLWithPath: name).lastPathComponent && !name.contains("..")
    }

    private func backup(_ file: URL) throws -> URL {
        let destination = file.deletingLastPathComponent()
            .appendingPathComponent("\(file.lastPathComponent).corrupt-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: file, to: destination)
        return destination
    }

    // MARK: - Index

    private struct IndexFile: Codable {
        var schemaVersion: Int
        var entries: [ConversationIndexEntry]
    }

    private func currentEntries() throws -> [ConversationIndexEntry] {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: indexURL)
            let file = try decoder.decode(IndexFile.self, from: data)
            guard file.schemaVersion == Self.indexVersion else {
                throw ConversationStoreError.unsupportedVersion(file.schemaVersion)
            }
            return file.entries
        } catch let error as ConversationStoreError {
            throw error
        } catch {
            _ = try backup(indexURL)
            return try rebuildIndex()
        }
    }

    private func writeIndex(_ entries: [ConversationIndexEntry]) throws {
        do {
            let file = IndexFile(schemaVersion: Self.indexVersion, entries: entries)
            let data = try encoder.encode(file)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            throw ConversationStoreError.io(error.localizedDescription)
        }
    }

    private func upsertIndex(entry: ConversationIndexEntry) throws {
        var entries = try currentEntries()
        entries.removeAll { $0.id == entry.id }
        entries.append(entry)
        try writeIndex(entries)
    }

    private func rebuildIndex() throws -> [ConversationIndexEntry] {
        var entries: [ConversationIndexEntry] = []
        let files = (try? FileManager.default.contentsOfDirectory(at: sessionsURL,
                                                                  includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            do {
                let data = try Data(contentsOf: file)
                let session = try decoder.decode(ConversationSessionRecord.self, from: data)
                guard session.schemaVersion == ConversationSessionRecord.currentVersion else { continue }
                entries.append(ConversationIndexEntry(session: session))
            } catch {
                _ = try? backup(file)
            }
        }
        let sorted = entries.sorted { $0.updatedAt > $1.updatedAt }
        try writeIndex(sorted)
        return sorted
    }
}
