import Foundation

public struct ConversationAttachmentRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let kind: AttachmentKind
    public let displayName: String
    public let mimeType: String
    public let byteCount: Int
    public let durationSeconds: Double?
    /// Relative to `attachments/<sessionID>/`; never an absolute user path.
    public let dataFileName: String?
    public let textFileName: String?

    public init(id: UUID, kind: AttachmentKind, displayName: String, mimeType: String,
                byteCount: Int, durationSeconds: Double? = nil,
                dataFileName: String? = nil, textFileName: String? = nil) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.durationSeconds = durationSeconds
        self.dataFileName = dataFileName
        self.textFileName = textFileName
    }
}

public struct ConversationMessageRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let role: String
    public let content: String
    public let toolCalls: [OllamaToolCall]?
    public let toolName: String?
    public let toolCallID: String?
    public let attachments: [ConversationAttachmentRecord]
    public let truncated: Bool
    public let hasAttachments: Bool
    public let attachmentTokenCost: Int

    public init(id: UUID = UUID(), role: String, content: String,
                toolCalls: [OllamaToolCall]? = nil, toolName: String? = nil,
                toolCallID: String? = nil, attachments: [ConversationAttachmentRecord] = [],
                truncated: Bool = false, hasAttachments: Bool = false,
                attachmentTokenCost: Int = 0) {
        self.id = id
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolName = toolName
        self.toolCallID = toolCallID
        self.attachments = attachments
        self.truncated = truncated
        self.hasAttachments = hasAttachments
        self.attachmentTokenCost = attachmentTokenCost
    }
}

public struct ConversationTurnRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let createdAt: Date
    public let user: ConversationMessageRecord
    /// Tool and assistant messages after the user message.
    public var messages: [ConversationMessageRecord]
    public var complete: Bool

    public init(id: UUID = UUID(), createdAt: Date = Date(), user: ConversationMessageRecord,
                messages: [ConversationMessageRecord] = [], complete: Bool = false) {
        self.id = id
        self.createdAt = createdAt
        self.user = user
        self.messages = messages
        self.complete = complete
    }
}

public struct ConversationSummaryRecord: Codable, Equatable, Sendable {
    public let text: String
    public let coveredTurnIDs: [UUID]
    public let createdAt: Date
    public let model: String?
    public let estimatedTokens: Int

    public init(text: String, coveredTurnIDs: [UUID], createdAt: Date = Date(),
                model: String? = nil, estimatedTokens: Int = 0) {
        self.text = text
        self.coveredTurnIDs = coveredTurnIDs
        self.createdAt = createdAt
        self.model = model
        self.estimatedTokens = estimatedTokens
    }
}

extension ConversationSummaryRecord {
    public var contextSummary: ContextSummary {
        ContextSummary(text: text, coveredTurnIDs: coveredTurnIDs, estimatedTokens: estimatedTokens)
    }
}

public struct ConversationSessionRecord: Codable, Equatable, Sendable, Identifiable {
    public static let currentVersion = 1

    public var schemaVersion: Int
    public let id: UUID
    public var title: String
    public let createdAt: Date
    public var updatedAt: Date
    public var revision: Int
    public var turns: [ConversationTurnRecord]
    public var summary: ConversationSummaryRecord?
    public var summarizedTurnCount: Int
    public var contextNotice: String?
    public var targetLedger: ConversationTargetLedger?
    public var lastOpenedAt: Date?
    public var pinned: Bool?
    public var taskCardDate: String?

    public init(id: UUID = UUID(), title: String = "Новый чат", createdAt: Date = Date(),
                updatedAt: Date = Date(), revision: Int = 0,
                turns: [ConversationTurnRecord] = [], summary: ConversationSummaryRecord? = nil,
                summarizedTurnCount: Int = 0, contextNotice: String? = nil,
                lastOpenedAt: Date? = nil, pinned: Bool? = nil,
                taskCardDate: String? = nil) {
        self.schemaVersion = Self.currentVersion
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.revision = revision
        self.turns = turns
        self.summary = summary
        self.summarizedTurnCount = summarizedTurnCount
        self.contextNotice = contextNotice
        self.targetLedger = nil
        self.lastOpenedAt = lastOpenedAt
        self.pinned = pinned
        self.taskCardDate = taskCardDate
    }

    /// Age source: the newest of the stored update and the last explicit open.
    public var activityDate: Date { max(updatedAt, lastOpenedAt ?? updatedAt) }

    public var messageCount: Int {
        turns.reduce(0) { $0 + 1 + $1.messages.count }
    }
}

public struct ConversationIndexEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let createdAt: Date
    public let updatedAt: Date
    public let revision: Int
    public let messageCount: Int
    public let lastOpenedAt: Date?
    public let pinned: Bool?

    public init(session: ConversationSessionRecord) {
        self.id = session.id
        self.title = session.title
        self.createdAt = session.createdAt
        self.updatedAt = session.updatedAt
        self.revision = session.revision
        self.messageCount = session.messageCount
        self.lastOpenedAt = session.lastOpenedAt
        self.pinned = session.pinned
    }

    public var activityDate: Date { max(updatedAt, lastOpenedAt ?? updatedAt) }
}

public struct ConversationBundle: Sendable {
    public let session: ConversationSessionRecord
    public let attachments: [UUID: ChatAttachment]
    /// Missing/corrupt attachment blobs are reported, not silently replaced.
    public let attachmentWarnings: [String]

    public init(session: ConversationSessionRecord, attachments: [UUID: ChatAttachment],
                attachmentWarnings: [String] = []) {
        self.session = session
        self.attachments = attachments
        self.attachmentWarnings = attachmentWarnings
    }
}

public enum ConversationStoreError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedVersion(Int)
    case notFound(UUID)
    case conflict(expected: Int, actual: Int)
    case corrupt(UUID, backup: URL)
    case corruptIndex(URL)
    case invalidAttachment(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            "Версия истории чатов \(version) не поддерживается; файлы не изменены."
        case .notFound(let id):
            "Чат \(id.uuidString) не найден."
        case .conflict(let expected, let actual):
            "Чат изменился (ожидалась версия \(expected), сейчас \(actual)). Откройте его заново."
        case .corrupt(_, let backup):
            "Файл чата повреждён; копия сохранена: \(backup.lastPathComponent)."
        case .corruptIndex(let backup):
            "Индекс чатов повреждён; копия сохранена: \(backup.lastPathComponent)."
        case .invalidAttachment(let reason):
            "Вложение не сохранено: \(reason)"
        case .io(let reason):
            "Не удалось сохранить историю чата: \(reason)"
        }
    }
}

public enum ConversationTitle {
    public static func make(from text: String) -> String {
        let collapsed = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return "Новый чат" }
        return String(collapsed.prefix(48))
    }
}

public enum ConversationCodec {
    public static func message(_ record: ConversationMessageRecord,
                               attachments: [UUID: ChatAttachment]) throws -> OllamaMessage {
        let loaded = record.attachments.compactMap { attachments[$0.id] }
        if record.role == "user", !loaded.isEmpty {
            return try AttachmentComposer.userMessage(text: record.content, attachments: loaded)
        }
        return OllamaMessage(role: record.role, content: record.content,
                             toolCalls: record.toolCalls, toolName: record.toolName,
                             toolCallID: record.toolCallID, truncated: record.truncated,
                             hasAttachments: record.hasAttachments,
                             attachmentTokenCost: record.attachmentTokenCost)
    }

    public static func messages(_ turn: ConversationTurnRecord,
                                attachments: [UUID: ChatAttachment]) throws -> [OllamaMessage] {
        [try message(turn.user, attachments: attachments)]
            + (try turn.messages.map { try message($0, attachments: attachments) })
    }

    public static func record(from message: OllamaMessage,
                              attachments: [ConversationAttachmentRecord] = []) -> ConversationMessageRecord {
        ConversationMessageRecord(role: message.role, content: message.content,
                                  toolCalls: message.toolCalls, toolName: message.toolName,
                                  toolCallID: message.toolCallID, attachments: attachments,
                                  truncated: message.truncated,
                                  hasAttachments: message.hasAttachments || !attachments.isEmpty,
                                  attachmentTokenCost: message.attachmentTokenCost)
    }
}
