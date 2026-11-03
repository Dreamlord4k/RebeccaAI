import Foundation

/// Trusted write permission derived from the user's request, never from tool output.
/// Only paths explicitly present in the request (or a daily target derived from it)
/// are allowed. Tool arguments cannot extend this set.
public struct WriteScope: Sendable, Equatable {
    public let filePaths: Set<String>
    public let directoryPaths: Set<String>
    public let directoryFileRoots: Set<String>

    public init(filePaths: Set<String> = [], directoryPaths: Set<String> = [],
                directoryFileRoots: Set<String> = []) {
        self.filePaths = Set(filePaths.compactMap(Self.normalize))
        self.directoryPaths = Set(directoryPaths.compactMap(Self.normalize))
        self.directoryFileRoots = Set(directoryFileRoots.compactMap(Self.normalize))
    }

    public static func from(userText: String, additionalFilePaths: [String] = []) -> WriteScope {
        if CommandVerb.startsNegatedAction(userText) { return WriteScope(filePaths: Set(additionalFilePaths)) }
        let text = userText
        let lower = text.lowercased()
        let createVerb = matches(#"(?<![\p{L}\p{N}_])(?:созда|создай|создать|сделай|сделать)"#, in: lower)
        let directoryNoun = matches(#"(?<![\p{L}\p{N}_])(?:папк|каталог|директори)"#, in: lower)
        let fileNoun = matches(#"(?<![\p{L}\p{N}_])(?:файл|заметк|документ|\.md|\.txt)"#, in: lower)
        let fileVerbs = #"(?<![\p{L}\p{N}_])(?:запиши|записать|сохрани|сохранить|перепиши|переписать|замени|заменить|обнови|обновить|допиши|дописать|поправь|поправить|вставь|вставить|измени|изменить|добавь|добавить|исправь|исправить)"#
        let hasFileVerb = matches(fileVerbs, in: lower)
        let hasExplicitPath = !explicitPaths(in: text).isEmpty
        let createFile = createVerb && (fileNoun || (hasExplicitPath && !directoryNoun))
        let createDirectory = createVerb && directoryNoun
        let fileIntent = hasFileVerb || createFile
        let directoryIntent = createDirectory
        guard fileIntent || directoryIntent else {
            return WriteScope(filePaths: Set(additionalFilePaths))
        }

        var filePaths = Set(additionalFilePaths.compactMap(normalize))
        var directoryPaths: Set<String> = []
        if directoryIntent {
            let verbs = #"(?<![\p{L}\p{N}_])(?:созда|создай|создать|сделай|сделать)"#
            directoryPaths.formUnion(pathsForIntent(in: text, verbPattern: verbs))
        }
        if fileIntent {
            let verbs = createFile ? #"(?<![\p{L}\p{N}_])(?:созда|создай|создать|запиши|записать|сохрани|сохранить|перепиши|переписать|замени|заменить|обнови|обновить|допиши|дописать|поправь|поправить|вставь|вставить|измени|изменить|добавь|добавить|исправь|исправить)"# : fileVerbs
            filePaths.formUnion(pathsForIntent(in: text, verbPattern: verbs))
        }
        let roots = fileIntent ? directoryPaths : []
        return WriteScope(filePaths: filePaths, directoryPaths: directoryPaths, directoryFileRoots: roots)
    }

    public func permitsFile(_ path: String) -> Bool {
        guard let value = Self.normalize(path) else { return false }
        if filePaths.contains(value) { return true }
        return directoryFileRoots.contains { root in
            value == root || value.hasPrefix(root == "/" ? "/" : root + "/")
        }
    }

    public func permitsDirectory(_ path: String) -> Bool {
        guard let value = Self.normalize(path) else { return false }
        if directoryPaths.contains(value) { return true }
        // Creating a missing parent of an explicitly requested nested directory is allowed.
        return directoryPaths.contains { requested in
            requested.hasPrefix(value == "/" ? "/" : value + "/")
        }
    }

    private static func pathsForIntent(in text: String, verbPattern: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: verbPattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        var result: Set<String> = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let afterRange = NSRange(location: match.range.upperBound, length: ns.length - match.range.upperBound)
            if let path = explicitPaths(in: ns.substring(with: afterRange)).first {
                result.insert(path)
                continue
            }
            let beforeStart = max(0, match.range.location - 120)
            let before = ns.substring(with: NSRange(location: beforeStart, length: match.range.location - beforeStart))
            if let path = explicitPaths(in: before).last, hasWritePreposition(before: before, path: path) {
                result.insert(path)
            }
        }
        return result
    }

    private static func hasWritePreposition(before: String, path: String) -> Bool {
        guard let range = before.range(of: path, options: .backwards) else { return false }
        let prefix = before[..<range.lowerBound].lowercased()
        let tail = " " + String(prefix.suffix(40)) + " "
        return [" в ", " на ", "файл ", "папк ", "каталог ", "заметк "].contains { tail.contains($0) }
    }

    private static func explicitPaths(in text: String) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        let add: (String) -> Void = { candidate in
            guard candidate.hasPrefix("/") || candidate.hasPrefix("~/"),
                  let normalized = normalize(candidate), seen.insert(normalized).inserted else { return }
            result.append(normalized)
        }
        if let quoted = try? NSRegularExpression(pattern: #"["'`]([^"'`\n]+)["'`]"#) {
            let ns = text as NSString
            for match in quoted.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                add(ns.substring(with: match.range(at: 1)))
            }
        }
        if let bare = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])(?:~|/)[^\s"'`<>|]+"#) {
            let ns = text as NSString
            for match in bare.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let value = ns.substring(with: match.range)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}›»"))
                add(value)
            }
        }
        return result
    }

    private static func normalize(_ path: String) -> String? {
        guard path.hasPrefix("/") || path.hasPrefix("~/") else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let value = parent.appendingPathComponent(url.lastPathComponent).path
        return value.hasPrefix("/") ? value : nil
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
