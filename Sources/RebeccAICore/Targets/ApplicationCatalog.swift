import Foundation

public struct ApplicationCatalogResult: Sendable {
    public let candidates: [TargetCandidate]
    public let inaccessibleDirectories: [String]

    public init(candidates: [TargetCandidate], inaccessibleDirectories: [String]) {
        self.candidates = candidates
        self.inaccessibleDirectories = inaccessibleDirectories
    }
}

public enum ApplicationCatalog {
    public static func equivalent(_ first: String, _ second: String) -> Bool {
        normalized(first) == normalized(second) && !normalized(first).isEmpty
    }

    private static func normalized(_ value: String) -> String {
        let latin = value.applyingTransform(.toLatin, reverse: false) ?? value
        let folded = latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let letters = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        var result = ""
        for scalar in letters {
            let character = Character(scalar)
            if result.last != character { result.append(character) }
        }
        if result == "tg" { return "telegram" }
        return result
    }

    public static func scan(directories: [URL], matching name: String) -> ApplicationCatalogResult {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ApplicationCatalogResult(candidates: [], inaccessibleDirectories: []) }
        var candidates: [TargetCandidate] = []
        var seen = Set<String>()
        var inaccessible: [String] = []
        for directory in directories {
            let entries: [URL]
            do {
                entries = try FileManager.default.contentsOfDirectory(at: directory,
                    includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            } catch {
                let nsError = error as NSError
                if nsError.domain != NSCocoaErrorDomain || nsError.code != NSFileReadNoSuchFileError {
                    inaccessible.append(directory.path)
                }
                continue
            }
            for entry in entries where entry.pathExtension.lowercased() == "app" {
                guard let bundle = Bundle(url: entry), let identifier = bundle.bundleIdentifier else { continue }
                let displayName = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (bundle.localizedInfoDictionary?["CFBundleName"] as? String)
                    ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (bundle.infoDictionary?["CFBundleName"] as? String)
                    ?? entry.deletingPathExtension().lastPathComponent
                let fileName = entry.deletingPathExtension().lastPathComponent
                guard equivalent(displayName, query) || equivalent(fileName, query) else { continue }
                let path = entry.standardizedFileURL.resolvingSymlinksInPath().path
                guard let target = try? FileTarget.resolve(path, allowDirectory: true), target.isDirectory else { continue }
                let identity = "\(path)#\(target.device):\(target.inode)"
                guard seen.insert(identity).inserted else { continue }
                candidates.append(TargetCandidate(id: identity, label: displayName, kind: .application,
                    source: .applicationCatalog, address: path, bundleIdentifier: identifier))
            }
        }
        return ApplicationCatalogResult(candidates: candidates.sorted { $0.address < $1.address },
                                        inaccessibleDirectories: inaccessible)
    }
}
