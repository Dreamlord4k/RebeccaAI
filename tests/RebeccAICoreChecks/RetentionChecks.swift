import Foundation
import RebeccAICore

private struct RetentionTestRoot {
    let url: URL
    init(_ checkRoot: String, _ name: String) {
        url = URL(fileURLWithPath: checkRoot)
            .appendingPathComponent("retention-\(name)-\(UUID().uuidString)", isDirectory: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

private func makeOldSession(_ store: ConversationStore, now: Date, days: Int,
                            title: String = "old") async throws -> ConversationSessionRecord {
    try await store.create(title: title,
                           now: now.addingTimeInterval(-Double(days) * 24 * 60 * 60))
}

func retentionChecks() async -> [(String, Bool)] {
    guard let checkRoot = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else {
        return [("retention directory configured", false)]
    }
    var results: [(String, Bool)] = []
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    // Boundary is inclusive: days-1 stays, days and days+1 are deleted.
    for (policy, days) in [(RetentionPeriod.sevenDays, 7),
                           (.thirtyDays, 30), (.ninetyDays, 90), (.year, 365)] {
        let root = RetentionTestRoot(checkRoot, "boundary-\(days)")
        defer { root.remove() }
        do {
            let store = ConversationStore(root: root.url)
            let young = try await makeOldSession(store, now: now, days: days - 1, title: "young")
            let boundary = try await makeOldSession(store, now: now, days: days, title: "boundary")
            let old = try await makeOldSession(store, now: now, days: days + 1, title: "old")
            let result = try await store.cleanup(history: policy, excluding: [], now: now)
            let remaining = try await store.list().map(\.id)
            results.append(("retention \(days)-day boundary",
                            result.deletedCount == 2
                            && remaining == [young.id]
                            && !remaining.contains(boundary.id)
                            && !remaining.contains(old.id)))
        } catch {
            results.append(("retention \(days)-day boundary", false))
        }
    }

    // lastOpenedAt protects an otherwise old chat.
    do {
        let root = RetentionTestRoot(checkRoot, "opened")
        defer { root.remove() }
        let store = ConversationStore(root: root.url)
        let session = try await makeOldSession(store, now: now, days: 30)
        _ = try await store.markOpened(session.id, now: now.addingTimeInterval(-24 * 60 * 60))
        let result = try await store.cleanup(history: .thirtyDays, excluding: [], now: now)
        let entry = try await store.list().first
        results.append(("retention lastOpenedAt protects an old chat",
                        result.deletedCount == 0 && entry?.lastOpenedAt != nil))
    } catch {
        results.append(("retention lastOpenedAt protects an old chat", false))
    }

    // Current/excluded and pinned are never deleted.
    do {
        let root = RetentionTestRoot(checkRoot, "excluded")
        defer { root.remove() }
        let store = ConversationStore(root: root.url)
        let excluded = try await makeOldSession(store, now: now, days: 30, title: "excluded")
        let pinned = try await makeOldSession(store, now: now, days: 30, title: "pinned")
        let removable = try await makeOldSession(store, now: now, days: 30, title: "remove")
        var pinnedSession = try await store.load(pinned.id)
        pinnedSession.pinned = true
        _ = try await store.save(pinnedSession, expectedRevision: pinnedSession.revision,
                                 now: now.addingTimeInterval(-30 * 24 * 60 * 60))
        let result = try await store.cleanup(history: .thirtyDays, excluding: [excluded.id], now: now)
        let remaining = Set(try await store.list().map(\.id))
        results.append(("retention excludes current and pinned chats",
                        result.deletedCount == 1
                        && remaining.contains(excluded.id)
                        && remaining.contains(pinned.id)
                        && !remaining.contains(removable.id)))
    } catch {
        results.append(("retention excludes current and pinned chats", false))
    }

    // Corrupt sessions are preserved, not treated as expired garbage.
    do {
        let root = RetentionTestRoot(checkRoot, "corrupt")
        defer { root.remove() }
        let store = ConversationStore(root: root.url)
        let session = try await makeOldSession(store, now: now, days: 30)
        let file = root.url.appendingPathComponent("sessions/\(session.id.uuidString).json")
        try Data("{broken".utf8).write(to: file, options: .atomic)
        let result = try await store.cleanup(history: .thirtyDays, excluding: [], now: now)
        results.append(("retention preserves corrupt sessions",
                        result.deletedCount == 0
                        && result.skippedCorruptSessionIDs == [session.id]
                        && FileManager.default.fileExists(atPath: file.path)))
    } catch {
        results.append(("retention preserves corrupt sessions", false))
    }

    // Attachment copies follow the chat; the external original is untouched.
    do {
        let root = RetentionTestRoot(checkRoot, "attachments")
        defer { root.remove() }
        let external = root.url.deletingLastPathComponent()
            .appendingPathComponent("retention-external-\(UUID().uuidString).txt")
        try Data("оригинал".utf8).write(to: external)
        defer { try? FileManager.default.removeItem(at: external) }
        let store = ConversationStore(root: root.url)
        let session = try await makeOldSession(store, now: now, days: 30)
        let attachment = ChatAttachment(kind: .text, displayName: "copy.txt", mimeType: "text/plain",
                                        byteCount: 7, text: "оригинал")
        let old = now.addingTimeInterval(-30 * 24 * 60 * 60)
        _ = try await store.beginTurn(sessionID: session.id, userText: "вложение",
                                      attachments: [attachment], expectedRevision: 0, now: old)
        let preview = try await store.cleanupPreview(history: .thirtyDays, excluding: [], now: now)
        let result = try await store.cleanup(history: .thirtyDays, excluding: [], now: now)
        let directory = root.url.appendingPathComponent("attachments/\(session.id.uuidString)")
        results.append(("retention removes app attachment copies only",
                        preview.count == 1 && preview.bytes > 0
                        && result.deletedCount == 1
                        && FileManager.default.fileExists(atPath: external.path)
                        && !FileManager.default.fileExists(atPath: directory.path)))
    } catch {
        results.append(("retention removes app attachment copies only", false))
    }

    // Failure injection: a session move failure must not remove attachments.
    do {
        let root = RetentionTestRoot(checkRoot, "move-failure")
        defer { root.remove() }
        let store = ConversationStore(root: root.url)
        let session = try await makeOldSession(store, now: now, days: 30)
        let attachment = ChatAttachment(kind: .text, displayName: "keep.txt", mimeType: "text/plain",
                                        byteCount: 4, text: "keep")
        let old = now.addingTimeInterval(-30 * 24 * 60 * 60)
        _ = try await store.beginTurn(sessionID: session.id, userText: "keep",
                                      attachments: [attachment], expectedRevision: 0, now: old)
        let sessions = root.url.appendingPathComponent("sessions")
        let original = try FileManager.default.attributesOfItem(atPath: sessions.path)[.posixPermissions]
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sessions.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: original], ofItemAtPath: sessions.path) }
        let result = try await store.cleanup(history: .thirtyDays, excluding: [], now: now)
        let directory = root.url.appendingPathComponent("attachments/\(session.id.uuidString)")
        let intact = try await store.loadBundle(session.id)
        results.append(("retention move failure keeps session and attachments",
                        result.deletedCount == 0
                        && result.failedSessionIDs == [session.id]
                        && FileManager.default.fileExists(atPath: directory.path)
                        && intact.attachments.count == 1))
    } catch {
        results.append(("retention move failure keeps session and attachments", false))
    }

    // Failure injection: an index write failure must restore every moved file.
    do {
        let root = RetentionTestRoot(checkRoot, "index-failure")
        defer { root.remove() }
        let setup = ConversationStore(root: root.url)
        let session = try await makeOldSession(setup, now: now, days: 30)
        let attachment = ChatAttachment(kind: .text, displayName: "restore.txt", mimeType: "text/plain",
                                        byteCount: 7, text: "restore")
        let old = now.addingTimeInterval(-30 * 24 * 60 * 60)
        _ = try await setup.beginTurn(sessionID: session.id, userText: "restore",
                                      attachments: [attachment], expectedRevision: 0, now: old)
        struct InjectedCleanupFailure: Error {}
        let failing = ConversationStore(root: root.url,
                                        indexWriteFailure: { throw InjectedCleanupFailure() })
        var failed = false
        do { _ = try await failing.cleanup(history: .thirtyDays, excluding: [], now: now) }
        catch { failed = true }
        let verify = ConversationStore(root: root.url)
        let list = try await verify.list()
        let bundle = try await verify.loadBundle(session.id)
        let directory = root.url.appendingPathComponent("attachments/\(session.id.uuidString)")
        let trash = (try? FileManager.default.contentsOfDirectory(atPath: root.url.path))?
            .filter { $0.hasPrefix(".cleanup-") } ?? []
        results.append(("retention index failure restores files and index",
                        failed && list.count == 1 && bundle.attachments.count == 1
                        && FileManager.default.fileExists(atPath: directory.path)
                        && trash.isEmpty))
    } catch {
        results.append(("retention index failure restores files and index", false))
    }

    // A stale index entry must remove its orphan attachment directory too.
    do {
        let root = RetentionTestRoot(checkRoot, "stale-attachments")
        defer { root.remove() }
        let store = ConversationStore(root: root.url)
        let session = try await makeOldSession(store, now: now, days: 30)
        let attachment = ChatAttachment(kind: .text, displayName: "stale.txt", mimeType: "text/plain",
                                        byteCount: 5, text: "stale")
        let old = now.addingTimeInterval(-30 * 24 * 60 * 60)
        _ = try await store.beginTurn(sessionID: session.id, userText: "stale",
                                      attachments: [attachment], expectedRevision: 0, now: old)
        let sessionFile = root.url.appendingPathComponent("sessions/\(session.id.uuidString).json")
        try FileManager.default.removeItem(at: sessionFile)
        let result = try await store.cleanup(history: .thirtyDays, excluding: [], now: now)
        let directory = root.url.appendingPathComponent("attachments/\(session.id.uuidString)")
        let list = try await store.list()
        results.append(("retention stale entry removes orphan attachments",
                        result.deletedCount == 0 && list.isEmpty
                        && !FileManager.default.fileExists(atPath: directory.path)))
    } catch {
        results.append(("retention stale entry removes orphan attachments", false))
    }

    // forever and idempotency.
    do {
        let root = RetentionTestRoot(checkRoot, "forever")
        defer { root.remove() }
        let store = ConversationStore(root: root.url)
        let session = try await makeOldSession(store, now: now, days: 1000)
        let forever = try await store.cleanup(history: .forever, excluding: [], now: now)
        let first = try await store.cleanup(history: .sevenDays, excluding: [], now: now)
        let second = try await store.cleanup(history: .sevenDays, excluding: [], now: now)
        let deleted = (try? await store.load(session.id)) == nil
        results.append(("retention forever and repeated cleanup are safe",
                        forever.deletedCount == 0 && first.deletedCount == 1
                        && second.deletedCount == 0 && deleted))
    } catch {
        results.append(("retention forever and repeated cleanup are safe", false))
    }

    return results
}
