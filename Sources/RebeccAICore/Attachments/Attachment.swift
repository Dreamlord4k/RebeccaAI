import Foundation

public enum AttachmentKind: String, Codable, Sendable, CaseIterable {
    case image
    case audio
    case text
}

/// A locally processed attachment. Binary payloads are kept in memory and are
/// never written to the tool journal or encoded as text in checkpoints.
public struct ChatAttachment: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let kind: AttachmentKind
    public let displayName: String
    public let mimeType: String
    public let byteCount: Int
    public let data: Data?
    public let text: String?
    public let durationSeconds: Double?

    public init(id: UUID = UUID(), kind: AttachmentKind, displayName: String, mimeType: String,
                byteCount: Int, data: Data? = nil, text: String? = nil, durationSeconds: Double? = nil) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.data = data
        self.text = text
        self.durationSeconds = durationSeconds
    }

    public var shortDescription: String {
        switch kind {
        case .image: "изображение"
        case .audio: "аудио"
        case .text: "документ"
        }
    }
}

public enum AttachmentError: Error, LocalizedError, Equatable, Sendable {
    case tooMany, tooLarge, empty, unsupportedFormat(String), corrupted(String), tooLong
    case contextBudget, cancelled

    public var errorDescription: String? {
        switch self {
        case .tooMany: "Можно приложить не более 4 файлов."
        case .tooLarge: "Файл слишком большой для вложения."
        case .empty: "Файл пустой."
        case .unsupportedFormat(let reason): "Формат не поддерживается: \(reason)"
        case .corrupted(let reason): "Не удалось прочитать файл: \(reason)"
        case .tooLong: "Документ слишком длинный."
        case .contextBudget: "Вложения не помещаются в контекст модели. Сократите их."
        case .cancelled: "Обработка вложения отменена."
        }
    }
}

public struct AttachmentLimits: Sendable, Equatable {
    public var maxFiles = 4
    public var maxTotalBytes = 20 * 1024 * 1024
    public var maxImageBytes = 10 * 1024 * 1024
    public var maxAudioBytes = 20 * 1024 * 1024
    public var maxTextBytes = 256 * 1024
    public var maxTextCharacters = 100_000
    public var maxImageDimension = 4096
    public var maxAudioSeconds = 60.0
    public var imageTokenCost = 1120
    public var audioTokenCostPerSecond = 25
    public var textTokenCostPerCharacter = 0.5
    public init() {}
}

public enum AttachmentPolicy {
    public static func validateCount(_ count: Int, limits: AttachmentLimits = AttachmentLimits()) throws {
        guard count <= limits.maxFiles else { throw AttachmentError.tooMany }
    }

    public static func validateTotal(_ attachments: [ChatAttachment], limits: AttachmentLimits = AttachmentLimits()) throws {
        guard !attachments.isEmpty else { return }
        try validateCount(attachments.count, limits: limits)
        guard attachments.reduce(0, { $0 + $1.byteCount }) <= limits.maxTotalBytes else { throw AttachmentError.tooLarge }
        for attachment in attachments {
            switch attachment.kind {
            case .image:
                guard attachment.byteCount <= limits.maxImageBytes else { throw AttachmentError.tooLarge }
            case .audio:
                guard attachment.byteCount <= limits.maxAudioBytes,
                      (attachment.durationSeconds ?? 0) <= limits.maxAudioSeconds else { throw AttachmentError.tooLarge }
            case .text:
                guard attachment.byteCount <= limits.maxTextBytes,
                      (attachment.text?.count ?? 0) <= limits.maxTextCharacters else { throw AttachmentError.tooLong }
            }
        }
    }

    public static func estimatedTokens(_ attachments: [ChatAttachment], limits: AttachmentLimits = AttachmentLimits()) -> Int {
        attachments.reduce(0) { total, attachment in
            switch attachment.kind {
            case .image: total + limits.imageTokenCost
            case .audio: total + Int((attachment.durationSeconds ?? 0) * Double(limits.audioTokenCostPerSecond))
            case .text: total + Int(Double(attachment.text?.count ?? 0) * limits.textTokenCostPerCharacter)
            }
        }
    }
}
