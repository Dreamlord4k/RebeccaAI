import Foundation
import RebeccAICore

func conversationStoreChecks() async -> [(String, Bool)] {
    guard let checkRoot = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else {
        return [("conversation store directory configured", false)]
    }
    let root = URL(fileURLWithPath: checkRoot).appendingPathComponent("conversations-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    var results: [(String, Bool)] = []

    do {
        let store = ConversationStore(root: root)
        try await store.prepare()
        let session = try await store.create(title: "Новый чат")
        let image = ChatAttachment(kind: .image, displayName: "photo.png", mimeType: "image/png",
                                   byteCount: 4, data: Data([1, 2, 3, 4]))
        let document = ChatAttachment(kind: .text, displayName: "note.txt", mimeType: "text/plain",
                                      byteCount: 5, text: "текст")
        let started = try await store.beginTurn(sessionID: session.id, userText: "Посмотри фото",
                                                attachments: [image, document], expectedRevision: 0)
        let finish = try await store.finishTurn(
            sessionID: session.id, turnID: started.turns[0].id,
            messages: [OllamaMessage(role: "user", content: "Посмотри фото"),
                       OllamaMessage(role: "assistant", content: "Вижу текст.")],
            expectedRevision: started.revision
        )
        let restarted = ConversationStore(root: root)
        let list = try await restarted.list()
        let bundle = try await restarted.loadBundle(session.id)
        let turn = bundle.session.turns.first
        let reconstructed = try ConversationCodec.messages(turn!, attachments: bundle.attachments)
        let restartOK = list.count == 1 && list[0].id == session.id && list[0].messageCount == 2
            && bundle.session.revision == finish.revision && turn?.complete == true
            && turn?.user.content == "Посмотри фото" && bundle.attachments.count == 2
            && reconstructed.first?.content.contains("текст") == true
            && reconstructed.first?.images?.count == 1
            && reconstructed.last?.content == "Вижу текст."
            && bundle.session.title.contains("Посмотри")
        results.append(("conversation store survives restart", restartOK))

        let second = try await restarted.create(title: "Второй")
        let two = try await restarted.list()
        try await restarted.delete(second.id)
        let one = try await restarted.list()
        let deleted = (try? await restarted.load(second.id)) == nil
        results.append(("conversation store explicit new/open/delete",
                        two.count == 2 && one.count == 1 && one[0].id == session.id && deleted))

        let external = root.deletingLastPathComponent().appendingPathComponent("external-\(UUID().uuidString).txt")
        try Data("чужой оригинал".utf8).write(to: external)
        defer { try? FileManager.default.removeItem(at: external) }
        let copy = ChatAttachment(kind: .text, displayName: "external.txt", mimeType: "text/plain",
                                  byteCount: 14, text: "чужой оригинал")
        let attached = try await restarted.beginTurn(sessionID: session.id, userText: "вложение",
                                                     attachments: [copy], expectedRevision: one[0].revision)
        _ = try await restarted.finishTurn(sessionID: session.id, turnID: attached.turns.last!.id,
                                           messages: [OllamaMessage(role: "assistant", content: "ок")],
                                           expectedRevision: attached.revision)
        try await restarted.delete(session.id)
        let attachmentDirectory = root.appendingPathComponent("attachments/\(session.id.uuidString)")
        results.append(("conversation delete keeps external file and removes app copy",
                        FileManager.default.fileExists(atPath: external.path)
                        && !FileManager.default.fileExists(atPath: attachmentDirectory.path)))
    } catch {
        results.append(("conversation store basic lifecycle", false))
        results.append(("error: \(error.localizedDescription)", false))
    }

    // Corrupt session: preserve a backup and do not silently delete the file.
    do {
        let store = ConversationStore(root: root)
        let session = try await store.create(title: "Повреждённый")
        let file = root.appendingPathComponent("sessions/\(session.id.uuidString).json")
        try Data("{broken".utf8).write(to: file)
        let loaded: ConversationSessionRecord?
        do { loaded = try await store.load(session.id) }
        catch let error as ConversationStoreError {
            loaded = nil
            let backup: URL? = { () -> URL? in
                if case .corrupt(_, let url) = error { return url }
                return nil
            }()
            let preserved = FileManager.default.fileExists(atPath: file.path)
                && backup.map { FileManager.default.fileExists(atPath: $0.path) } == true
            results.append(("conversation corrupt session preserves backup", preserved))
        }
        if loaded != nil { results.append(("conversation corrupt session rejects load", false)) }
    } catch {
        results.append(("conversation corrupt session setup", false))
    }

    // Corrupt index: rebuild from readable session files.
    do {
        let store = ConversationStore(root: root)
        _ = try await store.create(title: "Индекс")
        let index = root.appendingPathComponent("index.json")
        try Data("{broken".utf8).write(to: index)
        let reopened = ConversationStore(root: root)
        let list = try await reopened.list()
        let backups = (try? FileManager.default.contentsOfDirectory(atPath: root.path))?
            .filter { $0.hasPrefix("index.json.corrupt-") } ?? []
        results.append(("conversation corrupt index rebuilds without deleting sessions",
                        !backups.isEmpty && list.count == 1 && list[0].title == "Индекс"))
    } catch {
        results.append(("conversation corrupt index rebuilds without deleting sessions", false))
    }

    // Partial turn is visible after restart but is not complete.
    do {
        let store = ConversationStore(root: root)
        let session = try await store.create(title: "Частичный")
        let started = try await store.beginTurn(sessionID: session.id, userText: "Начало запроса",
                                                attachments: [], expectedRevision: 0)
        let restarted = ConversationStore(root: root)
        let bundle = try await restarted.loadBundle(session.id)
        results.append(("conversation partial turn is preserved and not complete",
                        bundle.session.turns.count == 1 && bundle.session.turns[0].complete == false
                        && bundle.session.turns[0].user.content == "Начало запроса"
                        && started.revision == bundle.session.revision))
    } catch {
        results.append(("conversation partial turn is preserved and not complete", false))
    }

    // Oversized attachment is rejected before the archive changes.
    do {
        let store = ConversationStore(root: root)
        let session = try await store.create(title: "Большой")
        let huge = ChatAttachment(kind: .text, displayName: "huge.txt", mimeType: "text/plain",
                                  byteCount: 100_001, text: String(repeating: "x", count: 100_001))
        let rejected: Bool
        do {
            _ = try await store.beginTurn(sessionID: session.id, userText: "вложение",
                                          attachments: [huge], expectedRevision: 0)
            rejected = false
        } catch ConversationStoreError.invalidAttachment {
            rejected = true
        }
        let bundle = try await store.loadBundle(session.id)
        results.append(("conversation oversized attachment rejected without archive loss",
                        rejected && bundle.session.turns.isEmpty))
    } catch {
        results.append(("conversation oversized attachment rejected without archive loss", false))
    }

    // A failed session write after attachment staging must not leave orphan blobs.
    do {
        let root = URL(fileURLWithPath: checkRoot)
            .appendingPathComponent("conversation-write-failure-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(root: root)
        let session = try await store.create(title: "Сбой записи")
        let sessions = root.appendingPathComponent("sessions")
        let attachment = ChatAttachment(kind: .text, displayName: "orphan.txt", mimeType: "text/plain",
                                        byteCount: 6, text: "orphan")
        let original = try FileManager.default.attributesOfItem(atPath: sessions.path)[.posixPermissions]
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sessions.path)
        var failed = false
        do {
            _ = try await store.beginTurn(sessionID: session.id, userText: "вложение",
                                          attachments: [attachment], expectedRevision: 0)
        } catch {
            failed = true
        }
        try FileManager.default.setAttributes([.posixPermissions: original], ofItemAtPath: sessions.path)
        let directory = root.appendingPathComponent("attachments/\(session.id.uuidString)")
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let bundle = try await store.loadBundle(session.id)
        results.append(("conversation failed session write removes orphan blobs",
                        failed && contents.isEmpty && bundle.session.turns.isEmpty))
    } catch {
        results.append(("conversation failed session write removes orphan blobs", false))
    }

    // Stale revision and stale finish are conflicts, not overwrites.
    do {
        let store = ConversationStore(root: root)
        let session = try await store.create(title: "Версии")
        let first = try await store.beginTurn(sessionID: session.id, userText: "раз", attachments: [],
                                              expectedRevision: 0)
        var conflict = false
        do {
            _ = try await store.beginTurn(sessionID: session.id, userText: "два", attachments: [],
                                          expectedRevision: 0)
        } catch ConversationStoreError.conflict {
            conflict = true
        }
        var finishConflict = false
        do {
            _ = try await store.finishTurn(sessionID: session.id, turnID: first.turns[0].id,
                                           messages: [OllamaMessage(role: "assistant", content: "старый")],
                                           expectedRevision: 0)
        } catch ConversationStoreError.conflict {
            finishConflict = true
        }
        let bundle = try await store.loadBundle(session.id)
        results.append(("conversation stale revision is a conflict",
                        conflict && finishConflict && bundle.session.turns.count == 1
                        && bundle.session.turns[0].complete == false))
    } catch {
        results.append(("conversation stale revision is a conflict", false))
    }

    do {
        let store = ConversationStore(root: root)
        let session = try await store.create(title: "Цели")
        let started = try await store.beginTurn(sessionID: session.id, userText: "Создай файл",
                                                attachments: [], expectedRevision: 0)
        let turnID = started.turns[0].id
        _ = try await store.recordTarget(sessionID: session.id, turnID: turnID,
                                         tool: "write_text", arguments: ["path": .string("/tmp/target.txt")],
                                         result: .object(["path": .string("/tmp/target.txt")]))
        let finished = try await store.finishTurn(sessionID: session.id, turnID: turnID,
                                                  messages: [OllamaMessage(role: "assistant", content: "Готово")],
                                                  expectedRevision: started.revision)
        let restored = try await ConversationStore(root: root).load(session.id)
        results.append(("confirmed target survives turn finish and restart",
                        finished.targetLedger?.resolve("Допиши в тот файл") == .path("/tmp/target.txt")
                        && restored.targetLedger == finished.targetLedger))
    } catch {
        results.append(("confirmed target survives turn finish and restart", false))
    }
    return results
}
