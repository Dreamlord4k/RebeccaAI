import Foundation
import RebeccAICore

struct ArchivedTurn {
    let id: UUID
    let revision: Int
}

@MainActor
extension ChatViewModel {
    func restoreArchive() async {
        guard let store = conversationStore, !didRestoreArchive else { return }
        didRestoreArchive = true
        do {
            let entries = try await store.list()
            conversations = entries
            guard !busy, history.turns.isEmpty, lines.isEmpty, let newest = entries.first else { return }
            await openConversation(newest.id, restoring: true)
        } catch {
            conversationError = "История чатов недоступна: \(error.localizedDescription)"
        }
    }

    func refreshConversationList() async {
        guard let store = conversationStore else { return }
        do {
            conversations = try await store.list()
        } catch {
            conversationError = "История чатов недоступна: \(error.localizedDescription)"
        }
    }

    /// Persist the user message before the model request. A crash during the
    /// request therefore leaves a visible incomplete turn, not a lost message.
    func archiveBeginTurn(text: String, attachments: [ChatAttachment],
                          generation: UUID) async -> ArchivedTurn? {
        guard let store = conversationStore, generation == sessionID else { return nil }
        var createdSession = false
        do {
            var existing: ConversationSessionRecord?
            do {
                existing = try await store.load(generation)
            } catch ConversationStoreError.notFound {
                existing = nil
            }
            if existing == nil {
                _ = try await store.create(id: generation, title: ConversationTitle.make(from: text))
                createdSession = true
                conversationRevision = 0
            } else {
                conversationRevision = existing?.revision ?? 0
            }
            let session = try await store.beginTurn(
                sessionID: generation, userText: text, attachments: attachments,
                expectedRevision: conversationRevision
            )
            guard generation == sessionID, let turn = session.turns.last else { return nil }
            conversationRevision = session.revision
            currentTurnID = turn.id
            await refreshConversationList()
            return ArchivedTurn(id: turn.id, revision: session.revision)
        } catch {
            if createdSession { try? await store.delete(generation) }
            conversationError = "История чата не сохранена: \(error.localizedDescription)"
            return nil
        }
    }

    func archiveFinishTurn(_ turn: ArchivedTurn, messages: [OllamaMessage], generation: UUID) async {
        guard let store = conversationStore, generation == sessionID else { return }
        do {
            let session = try await store.finishTurn(
                sessionID: generation, turnID: turn.id, messages: messages,
                expectedRevision: turn.revision
            )
            guard generation == sessionID else { return }
            conversationRevision = session.revision
            currentTurnID = nil
            await refreshConversationList()
        } catch {
            conversationError = "Ответ не добавлен в историю: \(error.localizedDescription)"
        }
    }

    func archiveImmediateTurn(userText: String, assistantText: String, generation: UUID) async {
        guard let store = conversationStore, generation == sessionID else { return }
        var createdSession = false
        do {
            var existing: ConversationSessionRecord?
            do {
                existing = try await store.load(generation)
            } catch ConversationStoreError.notFound {
                existing = nil
            }
            if existing == nil {
                _ = try await store.create(id: generation, title: ConversationTitle.make(from: userText))
                createdSession = true
                conversationRevision = 0
            } else {
                conversationRevision = existing?.revision ?? 0
            }
            let started = try await store.beginTurn(
                sessionID: generation, userText: userText, attachments: [],
                expectedRevision: conversationRevision
            )
            guard let turn = started.turns.last else { return }
            let finished = try await store.finishTurn(
                sessionID: generation, turnID: turn.id,
                messages: [OllamaMessage(role: "user", content: userText),
                           OllamaMessage(role: "assistant", content: assistantText)],
                expectedRevision: started.revision
            )
            guard generation == sessionID else { return }
            conversationRevision = finished.revision
            await refreshConversationList()
        } catch {
            if createdSession { try? await store.delete(generation) }
            conversationError = "История чата не сохранена: \(error.localizedDescription)"
        }
    }

    func openConversation(_ id: UUID, restoring: Bool = false) async {
        guard !busy, let store = conversationStore else { return }
        do {
            let bundle = try await store.loadBundle(id)
            guard !busy else { return }
            // Reuse the existing reset path so every transient choice,
            // attachment and per-message override is cleared atomically.
            newChat()
            sessionID = id
            conversationRevision = bundle.session.revision
            currentTurnID = nil
            contextNotice = bundle.session.contextNotice

            var restoredTurns: [[OllamaMessage]] = []
            var restoredLines: [ChatLine] = []
            for turn in bundle.session.turns {
                let loaded = (try? ConversationCodec.messages(turn, attachments: bundle.attachments)) ?? []
                guard !loaded.isEmpty else { continue }
                let turnAttachments = turn.user.attachments.compactMap { bundle.attachments[$0.id] }
                restoredLines.append(ChatLine(role: "Вы", text: turn.user.content,
                                              attachments: turnAttachments))
                if turn.complete {
                    restoredTurns.append(loaded)
                    for message in loaded.dropFirst()
                    where message.role == "assistant"
                        && message.toolCalls?.isEmpty != false
                        && !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        restoredLines.append(ChatLine(role: "Ответ", text: message.content))
                    }
                }
            }
            history.replace(turns: restoredTurns)
            lines = restoredLines
            if let warning = bundle.attachmentWarnings.first {
                message = warning
            } else if !restoring {
                message = ""
            }
            await refreshConversationList()
        } catch {
            conversationError = "Не удалось открыть чат: \(error.localizedDescription)"
        }
    }

    func deleteConversation(_ id: UUID) async {
        guard !busy, let store = conversationStore else { return }
        do {
            if id == sessionID { newChat() }
            try await store.delete(id)
            await refreshConversationList()
            message = "Чат удалён."
        } catch {
            conversationError = "Не удалось удалить чат: \(error.localizedDescription)"
        }
    }
}
