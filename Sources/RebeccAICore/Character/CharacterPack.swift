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

public struct CharacterManifest: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let id: String
    public let displayName: String
    public let palette: CharacterPalette
    public let speechStyle: String
    public let sprites: [String: CharacterSprite]

    func validate(directoryID: String) throws {
        guard schemaVersion == 1, id == directoryID,
              id.range(of: "^[a-z0-9][a-z0-9_-]{0,63}$", options: .regularExpression) != nil,
              !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, displayName.count <= 100,
              speechStyle.count <= 500, palette.valid,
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

public enum CharacterPackError: Error, Sendable {
    case invalidManifest, invalidPhrases, invalidPath, fileTooLarge
}
