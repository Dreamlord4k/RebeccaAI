import Foundation

public enum CharacterPackLoader {
    public static func load(root: URL, id: String) throws -> CharacterPack {
        guard id.range(of: "^[a-z0-9][a-z0-9_-]{0,63}$", options: .regularExpression) != nil else {
            throw CharacterPackError.invalidPath
        }
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let directory = base.appendingPathComponent(id, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        guard directory.path.hasPrefix(base.path + "/") else { throw CharacterPackError.invalidPath }
        let manifestData = try readFile("manifest.json", directory: directory, limit: 64 * 1024)
        let manifest: CharacterManifest
        do { manifest = try JSONDecoder().decode(CharacterManifest.self, from: manifestData) }
        catch { throw CharacterPackError.invalidManifest }
        try manifest.validate(directoryID: id)
        let phraseData = try readFile("phrases.json", directory: directory, limit: 256 * 1024)
        let phrases: PhraseBook
        do { phrases = try JSONDecoder().decode(PhraseBook.self, from: phraseData) }
        catch { throw CharacterPackError.invalidPhrases }
        let events = Set(["idle", "tool_success", "tool_error", "stress_high", "greeting", "cpu_high", "battery_low", "disk_full", "fact"])
        let emotions = Set(["neutral", "pleased", "irritated"])
        let entries = phrases.values.flatMap { $0.values }.flatMap { $0 }
        guard phrases.keys.allSatisfy(events.contains),
              phrases.values.allSatisfy({ $0.keys.allSatisfy(emotions.contains) }),
              entries.count <= 200, entries.allSatisfy({ !$0.isEmpty && $0.count <= 300 }) else {
            throw CharacterPackError.invalidPhrases
        }
        let facts: [AmbientFact]
        let factsURL = directory.appendingPathComponent("facts.json")
        if FileManager.default.fileExists(atPath: factsURL.path) {
            let factsData = try readFile("facts.json", directory: directory, limit: 96 * 1024)
            let file: AmbientFactCatalogFile
            do { file = try JSONDecoder().decode(AmbientFactCatalogFile.self, from: factsData) }
            catch { throw CharacterPackError.invalidFacts }
            guard file.schemaVersion == 1 else { throw CharacterPackError.invalidFacts }
            do { _ = try AmbientFactCatalog(facts: file.facts) }
            catch { throw CharacterPackError.invalidFacts }
            facts = file.facts
        } else {
            facts = []
        }
        return CharacterPack(root: directory, manifest: manifest, phrases: phrases, facts: facts)
    }

    public static func keepCurrentOnFailure(currentID: String?, preferredID: String?) -> Bool {
        guard let currentID else { return false }
        return preferredID == nil || preferredID == currentID
    }

    public static func select(root: URL, preferredID: String?) -> CharacterPack? {
        if let preferredID { return try? load(root: root, id: preferredID) }
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path))?.sorted() ?? []
        for id in ids { if let pack = try? load(root: root, id: id) { return pack } }
        return nil
    }

    private static func readFile(_ name: String, directory: URL, limit: Int) throws -> Data {
        let file = directory.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
        guard file.path.hasPrefix(directory.path + "/") else { throw CharacterPackError.invalidPath }
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw CharacterPackError.invalidPath }
        guard let size = (attributes[.size] as? NSNumber)?.intValue, size <= limit else { throw CharacterPackError.fileTooLarge }
        let data = try Data(contentsOf: file)
        guard data.count <= limit else { throw CharacterPackError.fileTooLarge }
        return data
    }
}
