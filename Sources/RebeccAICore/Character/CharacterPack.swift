import Foundation

public enum CharacterPose: String, CaseIterable, Codable, Sendable {
    case idle, thinking, speaking, pleased, error, breakdown
}

public struct CharacterPalette: Codable, Equatable, Sendable {
    public let primary: String
    public let secondary: String
    public let danger: String
    public let background: String

    var valid: Bool {
        [primary, secondary, danger, background].allSatisfy {
            $0.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
        }
    }
}

public struct CharacterSprite: Codable, Equatable, Sendable {
    public let file: String
    public let frameWidth: Int
    public let frameHeight: Int
    public let frames: Int
    public let fps: Int

    var valid: Bool {
        file.hasPrefix("sprites/") && file.lowercased().hasSuffix(".png") &&
        !file.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) &&
        (1...4096).contains(frameWidth) && (1...4096).contains(frameHeight) &&
        (1...64).contains(frames) && (1...12).contains(fps)
    }
}

public struct CharacterDialogueExample: Codable, Equatable, Sendable {
    public let user: String
    public let assistant: String
    public let technique: String?
    public init(user: String, assistant: String, technique: String? = nil) { self.user = user; self.assistant = assistant; self.technique = technique }
}

public struct CharacterManifest: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let id: String
    public let displayName: String
    public let palette: CharacterPalette
    public let identity: String?
    public let speechStyle: String
    public let conversationGuidance: String?
    public let dialogueExamples: [CharacterDialogueExample]?
    public let sprites: [String: CharacterSprite]

    func validate(directoryID: String) throws {
        guard schemaVersion == 1, id == directoryID,
              id.range(of: "^[a-z0-9][a-z0-9_-]{0,63}$", options: .regularExpression) != nil,
              !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, displayName.count <= 100,
              (identity?.count ?? 0) <= 600, speechStyle.count <= 500, (conversationGuidance?.count ?? 0) <= 1000,
              (dialogueExamples?.count ?? 0) <= 5,
              dialogueExamples?.allSatisfy({ !$0.user.isEmpty && !$0.assistant.isEmpty && $0.user.count <= 400 && $0.assistant.count <= 600 && ($0.technique?.count ?? 0) <= 400 }) != false, palette.valid,
              sprites.allSatisfy({ CharacterPose(rawValue: $0.key) != nil && $0.value.valid }) else {
            throw CharacterPackError.invalidManifest
        }
    }
}

public typealias PhraseBook = [String: [String: [String]]]

public struct CharacterPack: Sendable {
    public let root: URL
    public let manifest: CharacterManifest
    public let phrases: PhraseBook
    /// Optional verified ambient facts. A pack without facts.json keeps working.
    public let facts: [AmbientFact]

    public func spriteURL(for pose: CharacterPose) -> URL? {
        guard let sprite = manifest.sprites[pose.rawValue] else { return nil }
        let url = root.appendingPathComponent(sprite.file).resolvingSymlinksInPath().standardizedFileURL
        let prefix = root.path == "/" ? "/" : root.path + "/"
        guard url.path.hasPrefix(prefix), let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = (attributes[.size] as? NSNumber)?.intValue, size <= 8 * 1024 * 1024 else { return nil }
        return url
    }
}

public enum CharacterPackError: Error, LocalizedError, Sendable {
    case invalidManifest, invalidPhrases, invalidFacts, invalidPath, fileTooLarge
    public var errorDescription: String? {
        switch self {
        case .invalidManifest: "Некорректный manifest пака персонажа."
        case .invalidPhrases: "Некорректный файл фраз персонажа."
        case .invalidFacts: "Некорректный файл фактов персонажа."
        case .invalidPath: "Недопустимый путь к файлу пака."
        case .fileTooLarge: "Файл пака превышает допустимый размер."
        }
    }
}
