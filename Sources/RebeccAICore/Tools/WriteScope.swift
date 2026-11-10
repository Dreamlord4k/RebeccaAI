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
        let hasExplicitPath = !explicitPathMatches(in: text).isEmpty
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
            filePaths.formUnion(pathsForIntent(in: text, verbPattern: verbs, includeOpeningTarget: createFile))
        }
        if directoryPaths.count == 1, hasFileVerb,
           let regex = try? NSRegularExpression(pattern: #"(?i)\b(?:туда|в\s+не[её])\s+([\p{L}\p{N}_.-]+\.(?:txt|md))\b"#),
           let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
           let root = directoryPaths.first {
            let prefix = (text as NSString).substring(to: match.range.location)
            if !isNearNegation(prefix) {
                let name = (text as NSString).substring(with: match.range(at: 1))
                filePaths.insert(URL(fileURLWithPath: root).appendingPathComponent(name).path)
            }
        }
        return WriteScope(filePaths: filePaths, directoryPaths: directoryPaths)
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

    /// Paths explicitly present in the user text. These are targets, not an
    /// effect permission: the authority layer still decides whether the user
    /// asked for a write, an opening or something else.
    public static func mentionedPaths(in text: String) -> [String] {
        explicitPathMatches(in: text).map(\.value)
    }

    private struct ExplicitPath {
        let value: String
        let range: NSRange
    }

    private static func pathsForIntent(in text: String, verbPattern: String,
                                       includeOpeningTarget: Bool = false) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: verbPattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        let paths = explicitPathMatches(in: text)
        let actions = CommandVerb.actionRanges(in: text)
        let openings = includeOpeningTarget ? CommandVerb.openingRanges(in: text) : []
        var result: Set<String> = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let preceding = max(0, match.range.location - 32)
            let beforeAction = segment(in: ns, from: preceding, to: match.range.location)
            if beforeAction.range(of: #"(?i)(?:^|[^\p{L}])(?:не|нет)\s+(?:(?:надо|нужно|стоит|хочу)\s+)?(?:(?:ты|вы)\s+)?$"#, options: .regularExpression) != nil { continue }
            let previousAction = actions.last { $0.upperBound <= match.range.location }
            let clauseStart = previousAction?.upperBound ?? 0
            let clauseEnd = actions.first { $0.location >= match.range.upperBound }?.location ?? ns.length
            let after = paths.filter {
                $0.range.location >= match.range.upperBound && $0.range.upperBound <= clauseEnd
            }.filter { path in
                !isNearNegation(segment(in: ns, from: match.range.upperBound, to: path.range.location))
            }
            if let path = after.first(where: { hasWritePreposition(
                segment(in: ns, from: match.range.upperBound, to: $0.range.location)
            ) }) ?? after.first {
                result.insert(path.value)
                continue
            }
            // "Создай и открой <path>" creates the same explicit target that the
            // immediately following opening action names.
            if let next = actions.first(where: { $0.location >= match.range.upperBound }),
               let opening = openings.first(where: { $0.location == next.location }) {
                let openingEnd = actions.first { $0.location >= opening.upperBound }?.location ?? ns.length
                if let path = paths.first(where: {
                    $0.range.location >= opening.upperBound && $0.range.upperBound <= openingEnd &&
                    !isNearNegation(segment(in: ns, from: opening.upperBound, to: $0.range.location))
                }) {
                    result.insert(path.value)
                    continue
                }
            }
            // A path before the verb is only trusted in the first action of the
            // request. After another verb it is more likely that verb's object.
            guard previousAction == nil else { continue }
            if let path = paths.last(where: {
                $0.range.upperBound <= match.range.location && $0.range.location >= clauseStart
            }), !isNearNegation(segment(in: ns, from: clauseStart, to: path.range.location)),
               hasWritePreposition(segment(in: ns, from: clauseStart, to: path.range.location)) {
                result.insert(path.value)
            }
        }
        return result
    }

    private static func segment(in ns: NSString, from start: Int, to end: Int) -> String {
        guard end > start else { return "" }
        return ns.substring(with: NSRange(location: start, length: end - start))
    }

    private static func hasWritePreposition(_ segment: String) -> Bool {
        let tail = " " + String(segment.suffix(40)).lowercased() + " "
        return [" в ", " на ", "файл ", "папк ", "каталог ", "заметк "].contains { tail.contains($0) }
    }

    private static func isNearNegation(_ segment: String) -> Bool {
        let tail = " " + String(segment.suffix(32)).lowercased() + " "
        return tail.contains(" не ")
    }

    private static func explicitPathMatches(in text: String) -> [ExplicitPath] {
        let ns = text as NSString
        var candidates: [(value: String, range: NSRange)] = []
        var quotedPathRanges: [NSRange] = []
        if let quoted = try? NSRegularExpression(pattern: #"["'`]([^"'`\n]+)["'`]"#) {
            for match in quoted.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let range = match.range(at: 1)
                let value = ns.substring(with: range)
                guard value.hasPrefix("/") || value.hasPrefix("~/") else { continue }
                quotedPathRanges.append(match.range)
                candidates.append((value, range))
            }
        }
        if let bare = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])(?:~|/)[^\s"'`<>|]+"#) {
            for match in bare.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if quotedPathRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
                let value = ns.substring(with: match.range)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}›»"))
                candidates.append((value, match.range))
            }
        }
        candidates.sort { $0.range.location < $1.range.location }
        var result: [ExplicitPath] = []
        var seen: Set<String> = []
        for candidate in candidates {
            guard candidate.value.hasPrefix("/") || candidate.value.hasPrefix("~/"),
                  let normalized = normalize(candidate.value), seen.insert(normalized).inserted else { continue }
            result.append(ExplicitPath(value: normalized, range: candidate.range))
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
