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
            let retention = services.settings?.historyRetention ?? .forever
            if retention != .forever {
                do {
                    let cleanup = try await store.cleanup(history: retention,
                                                          excluding: [sessionID], now: Date())
                    if cleanup.deletedCount > 0 {
                        NSLog("C2 retention: deleted \(cleanup.deletedCount) old chats, freed \(cleanup.freedBytes) bytes")
                    }
                } catch {
                    conversationError = "Автоочистка старых чатов не выполнена: \(error.localizedDescription)"
                }
            }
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
            await persistTaskCardDate()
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
            let marked = try? await store.markOpened(id)
            conversationRevision = marked?.revision ?? bundle.session.revision
            currentTurnID = nil
            currentSummary = bundle.session.summary?.contextSummary
            targetLedger = bundle.session.targetLedger ?? ConversationTargetLedger()
            contextEstimate = nil
            contextNotice = bundle.session.contextNotice

            var restoredTurns: [[OllamaMessage]] = []
            var restoredLines: [ChatLine] = []
            for turn in bundle.session.turns {
                let loaded = (try? ConversationCodec.messages(turn, attachments: bundle.attachments)) ?? []
                guard !loaded.isEmpty else { continue }
                let turnAttachments = turn.user.attachments.compactMap { bundle.attachments[$0.id] }
                restoredLines.append(ChatLine(role: "Вы", text: turn.user.content,
                                              attachments: turnAttachments, timestamp: turn.createdAt))
                if turn.complete {
                    restoredTurns.append(loaded)
                    for message in loaded.dropFirst()
                    where message.role == "assistant"
                        && message.toolCalls?.isEmpty != false
                        && !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        restoredLines.append(ChatLine(role: "Ответ", text: message.content, timestamp: turn.createdAt))
                    }
                }
            }
            history.replace(turns: restoredTurns)
            lines = restoredLines
            if let cardDate = bundle.session.taskCardDate {
                await showTaskCard(date: cardDate, persist: false)
            } else {
                taskCard = nil
            }
            if let warning = bundle.attachmentWarnings.first {
                message = composedMessage(warning)
            } else if let notice = bundle.session.contextNotice {
                message = notice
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

    func retentionPreview(_ history: RetentionPeriod) async -> RetentionCleanupPreview? {
        guard let store = conversationStore else { return nil }
        return try? await store.cleanupPreview(history: history, excluding: [sessionID], now: Date())
    }

    func cleanupOldConversations(_ history: RetentionPeriod) async -> RetentionCleanupResult? {
        guard let store = conversationStore else { return nil }
        do {
            let result = try await store.cleanup(history: history, excluding: [sessionID], now: Date())
            await refreshConversationList()
            return result
        } catch {
            conversationError = "Не удалось очистить старые чаты: \(error.localizedDescription)"
            return nil
        }
    }
}

@MainActor
extension ChatViewModel {
    /// Compact only when the last full-window estimate crossed the trigger (or
    /// the prompt had to omit turns). One summary attempt and one retry live in
    /// `ContextSummarizer`; a failure keeps the old summary and warns.
    @discardableResult
    func compactIfNeeded(generation: UUID, newTurnTokens: Int = 0) async -> Bool {
        guard let store = conversationStore, generation == sessionID,
              let estimate = contextEstimate else { return false }
        let crossed = estimate.needsCompaction || estimate.omittedTurns > 0
            || estimate.fullPromptTokens + newTurnTokens > estimate.compactionTrigger
        guard crossed else { return false }
        guard let bundle = try? await store.loadBundle(generation),
              let budget = try? ContextBudget(contextTokens: estimate.contextTokens,
                                              outputReserve: estimate.outputReserve) else {
            return false
        }
        // Generate only if some real summary room exists. Use the actual
        // summary text in ContextBuilder; the cap is a maximum, not a
        // reservation that should disable compaction for short summaries.
        let fixed = estimate.systemTokens + estimate.toolsTokens + estimate.currentTokens
        let availableForSummary = budget.availableInput - fixed - budget.minimumRecentReserve
        guard availableForSummary > 0 else { return false }
        let effectiveSummaryCap = min(budget.summaryCap, availableForSummary)
        let complete = bundle.session.turns.filter(\.complete)
        let already = min(max(0, bundle.session.summarizedTurnCount), complete.count)
        let alreadyIDs = Array(complete.prefix(already).map(\.id))
        let plan = ContextCompactor.plan(session: bundle.session, budget: budget, fixedTokens: fixed,
                                        summaryCap: effectiveSummaryCap)
        guard plan.needsCompaction, !plan.turnsToSummarize.isEmpty else { return false }

        var settings = services.settings?.model ?? ModelSettings()
        settings.contextTokens = min(settings.contextTokens, estimate.contextTokens)
        let deadline = Date().addingTimeInterval(TimeInterval(settings.requestTimeoutSeconds))
        do {
            message = "Сокращаю контекст…"
            let summary = try await services.summarizeConversation(
                oldSummary: bundle.session.summary,
                turns: plan.turnsToSummarize,
                alreadyCoveredTurnIDs: alreadyIDs,
                budget: budget,
                settings: settings,
                deadline: deadline,
                maxSummaryTokens: effectiveSummaryCap
            )
            guard generation == sessionID else { return false }
            let covered = Set(summary.coveredTurnIDs)
            let coveredCount = complete.prefix { covered.contains($0.id) }.count
            let newCount = min(plan.summarizedTurnCount, coveredCount)
            guard newCount > already else {
                message = contextNotice ?? ""
                return false
            }
            let notice = "Контекст сокращён: часть старой истории передана кратким содержанием."
            let saved = try await store.updateSummary(
                sessionID: generation, summary: summary, summarizedTurnCount: newCount,
                contextNotice: notice, expectedRevision: bundle.session.revision
            )
            guard generation == sessionID else { return false }
            currentSummary = saved.summary?.contextSummary
            conversationRevision = saved.revision
            contextNotice = notice
            message = notice
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard generation == sessionID else { return false }
            let notice = "Краткое содержание недоступно; используются последние сообщения."
            contextNotice = notice
            message = notice
            if let saved = try? await store.updateContextNotice(
                sessionID: generation, notice: notice,
                expectedRevision: bundle.session.revision
            ) {
                conversationRevision = saved.revision
            }
            return false
        }
    }
}
