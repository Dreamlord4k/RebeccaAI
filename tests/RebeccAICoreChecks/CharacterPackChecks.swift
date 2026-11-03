import Foundation
import RebeccAICore

func characterPackChecks() -> [(String, Bool)] {
    guard let root = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else { return [("character fixture directory configured", false)] }
    let base = URL(fileURLWithPath: root).appendingPathComponent("packs-\(UUID().uuidString)")
    let folder = base.appendingPathComponent("other")
    defer { try? FileManager.default.removeItem(at: base) }
    let manifest = """
    {"schemaVersion":1,"id":"other","displayName":"Другой персонаж",
     "palette":{"primary":"#123456","secondary":"#AABBCC","danger":"#FF0000","background":"#000000"},
     "speechStyle":"Кратко", "sprites":{"idle":{"file":"sprites/idle.png","frameWidth":64,"frameHeight":64,"frames":1,"fps":1}}}
    """
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifestURL = folder.appendingPathComponent("manifest.json")
        let phrasesURL = folder.appendingPathComponent("phrases.json")
        try Data(manifest.utf8).write(to: manifestURL)
        try Data("{\"greeting\":{\"neutral\":[\"Привет\"]}}".utf8).write(to: phrasesURL)
        let pack = try CharacterPackLoader.load(root: base, id: "other")
        let actualRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("characters")
        let actual = try? CharacterPackLoader.load(root: actualRoot, id: "rebecca")
        let other = pack.manifest.id == "other" && pack.manifest.conversationGuidance == nil && pack.manifest.dialogueExamples == nil && pack.phrases["greeting"]?["neutral"] == ["Привет"]
        let selection = CharacterPackLoader.select(root: base, preferredID: nil)?.manifest.id == "other"
            && CharacterPackLoader.select(root: base, preferredID: "missing") == nil
        let missing = pack.spriteURL(for: .idle) == nil
        let escape = (try? CharacterPackLoader.load(root: base, id: "../other")) == nil
        try Data(manifest.replacingOccurrences(of: "#123456", with: "bad").utf8).write(to: manifestURL)
        let invalidPalette = (try? CharacterPackLoader.load(root: base, id: "other")) == nil
        try Data(manifest.utf8).write(to: manifestURL)
        try Data("{not-json".utf8).write(to: phrasesURL)
        let invalidPhrases = (try? CharacterPackLoader.load(root: base, id: "other")) == nil
        try Data(repeating: 65, count: 65537).write(to: manifestURL)
        let oversized = (try? CharacterPackLoader.load(root: base, id: "other")) == nil
        return [
            ("other character pack and phrases load", other),
            ("character pack contains validated dialogue examples", actual?.manifest.dialogueExamples?.count == 5 && actual?.manifest.conversationGuidance?.isEmpty == false && actual?.manifest.identity?.isEmpty == false),
            ("character selection handles default and missing ID", selection),
            ("failed reload keeps current character unless another was selected",
             CharacterPackLoader.keepCurrentOnFailure(currentID: "other", preferredID: nil)
             && CharacterPackLoader.keepCurrentOnFailure(currentID: "other", preferredID: "other")
             && !CharacterPackLoader.keepCurrentOnFailure(currentID: "other", preferredID: "different")
             && !CharacterPackLoader.keepCurrentOnFailure(currentID: nil, preferredID: nil)),
            ("missing sprite remains optional", missing),
            ("character paths reject traversal", escape),
            ("invalid palette and phrases rejected", invalidPalette && invalidPhrases),
            ("oversized character manifest rejected", oversized),
        ]
    } catch { return [("character pack fixture completed", false)] }
}
