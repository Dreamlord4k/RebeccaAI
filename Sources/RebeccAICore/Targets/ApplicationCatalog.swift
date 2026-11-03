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
        let strictFirst = strictNormalized(first), strictSecond = strictNormalized(second)
        if strictFirst == strictSecond { return true }
        guard !strictFirst.isEmpty, !strictSecond.isEmpty,
              strictFirst.first == strictSecond.first,
              min(strictFirst.count, strictSecond.count) >= 4,
              !isPluralPair(strictFirst, strictSecond) else { return false }
        return matchDistance(Array(normalized(first)), Array(normalized(second))) != nil
    }

    private static func strictNormalized(_ value: String) -> String {
        let latin = value.applyingTransform(.toLatin, reverse: false) ?? value
        let folded = latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func isPluralPair(_ first: String, _ second: String) -> Bool {
        let short = first.count <= second.count ? first : second
        let long = first.count <= second.count ? second : first
        return (long == short + "s" || long == short + "es") && short.count <= 6
    }

    fileprivate static func matchDistance(_ a: [Character], _ b: [Character]) -> Int? {
        guard !a.isEmpty, !b.isEmpty, a.count <= 200, b.count <= 200 else { return nil }
        if a == b { return 0 }
        let minimumLength = min(a.count, b.count)
        let limit = minimumLength >= 8 ? 2 : (minimumLength >= 4 ? 1 : 0)
        guard limit > 0, abs(a.count - b.count) <= limit else { return nil }
        var rows = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1)
                }
            }
        }
        return rows[a.count][b.count] <= limit ? rows[a.count][b.count] : nil
    }

    fileprivate static func normalized(_ value: String) -> String {
        let latin = value.applyingTransform(.toLatin, reverse: false) ?? value
        let folded = latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let letters = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        var result = ""
        for scalar in letters {
            let character = Character(scalar)
            if result.last != character { result.append(character) }
        }
        return result
    }

    public static func bundleIdentifier(at url: URL) -> String? {
        infoDictionary(at: url)?["CFBundleIdentifier"] as? String
    }

    private static func infoDictionary(at url: URL) -> [String: Any]? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = value as? [String: Any] else { return nil }
        return dictionary
    }

    public static func scan(directories: [URL], matching name: String) -> ApplicationCatalogResult {
        snapshot(directories: directories).matching(name)
    }

    public static func snapshot(directories: [URL]) -> ApplicationCatalogSnapshot {
        var records: [ApplicationCatalogSnapshot.Record] = []
        var inaccessible: [String] = []
        for directory in directories {
            let entries: [URL]
            do {
                entries = try FileManager.default.contentsOfDirectory(at: directory,
                    includingPropertiesForKeys: [.isDirectoryKey], options: [])
            } catch {
                let nsError = error as NSError
                if nsError.domain != NSCocoaErrorDomain || nsError.code != NSFileReadNoSuchFileError {
                    inaccessible.append(directory.path)
                }
                continue
            }
            let coreServices = directory.path.hasPrefix("/System/Library/CoreServices")
            for entry in entries where entry.pathExtension.lowercased() == "app" {
                guard let info = infoDictionary(at: entry),
                      let identifier = info["CFBundleIdentifier"] as? String else { continue }
                let agent = (info["LSUIElement"] as? Bool) == true ||
                    (info["LSUIElement"] as? String) == "1" ||
                    (info["LSBackgroundOnly"] as? Bool) == true
                if coreServices && agent { continue }
                let displayName = (info["CFBundleDisplayName"] as? String)
                    ?? (info["CFBundleName"] as? String)
                    ?? entry.deletingPathExtension().lastPathComponent
                let fileName = entry.deletingPathExtension().lastPathComponent
                var names = [displayName, fileName]
                if let types = info["CFBundleURLTypes"] as? [[String: Any]] {
                    for type in types {
                        if let name = type["CFBundleURLName"] as? String { names.append(name) }
                        if let schemes = type["CFBundleURLSchemes"] as? [String] { names.append(contentsOf: schemes) }
                    }
                }
                let path = entry.standardizedFileURL.resolvingSymlinksInPath().path
                guard let target = try? FileTarget.resolve(path, allowDirectory: true), target.isDirectory else { continue }
                let identity = "\(path)#\(target.device):\(target.inode)"
                let candidate = TargetCandidate(id: identity, label: displayName, kind: .application,
                    source: .applicationCatalog, address: path, bundleIdentifier: identifier)
                records.append(.init(candidate: candidate, names: names.map { Array(normalized($0)) }))
            }
        }
        return ApplicationCatalogSnapshot(records: records, inaccessibleDirectories: inaccessible)
    }
}

public struct ApplicationCatalogSnapshot: Sendable {
    fileprivate struct Record: Sendable {
        let candidate: TargetCandidate
        let names: [[Character]]
    }
    fileprivate let records: [Record]
    public let inaccessibleDirectories: [String]

    public func matching(_ name: String) -> ApplicationCatalogResult {
        let query = Array(ApplicationCatalog.normalized(name.trimmingCharacters(in: .whitespacesAndNewlines)))
        guard !query.isEmpty else { return ApplicationCatalogResult(candidates: [], inaccessibleDirectories: []) }
        var candidates: [TargetCandidate] = [], seen = Set<String>()
        var best: Int?
        for record in records {
            guard let distance = record.names.compactMap({ ApplicationCatalog.matchDistance($0, query) }).min() else { continue }
            if let best, distance > best { continue }
            if best == nil || distance < best! { candidates.removeAll(); seen.removeAll(); best = distance }
            if seen.insert(record.candidate.id).inserted { candidates.append(record.candidate) }
        }
        return ApplicationCatalogResult(candidates: candidates.sorted { $0.address < $1.address }, inaccessibleDirectories: inaccessibleDirectories)
    }
}
