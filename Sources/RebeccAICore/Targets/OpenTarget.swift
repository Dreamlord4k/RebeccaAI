import Foundation

public enum OpenTarget: Equatable, Sendable {
    case file(String)
    case folder(String)
    case note(String)
    case website(String)
    case application(String)
    case unknown(String)
}

public enum OpenTargetParser {
    public static func parse(_ raw: String, aliases: [SiteAlias] = [], siteNouns: [String] = ["сайт", "портал"]) -> OpenTarget {
        let subject = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'«»`"))
        guard !subject.isEmpty else { return .unknown(subject) }
        let lower = subject.lowercased()
        if lower.hasPrefix("файл ") || lower == "файл" {
            return .file(afterNoun(subject) ?? subject)
        }
        if lower.hasPrefix("папк") || lower.hasPrefix("каталог") || lower.hasPrefix("директори") {
            return .folder(afterNoun(subject) ?? subject)
        }
        if lower.hasPrefix("заметк") {
            return .note(noteName(afterNoun(subject) ?? subject))
        }
        if subject.contains("://") { return .website(subject) }
        if looksLikePath(subject) { return .file(subject) }
        if let site = WebsiteResolver.explicitName(subject, nouns: siteNouns), !site.isEmpty {
            return .website(site)
        }
        if aliases.contains(where: { $0.name.caseInsensitiveCompare(subject) == .orderedSame }) {
            return .website(subject)
        }
        if subject.contains("://") || (subject.contains(".") && !subject.contains(" ")) {
            return .website(subject)
        }
        return .application(subject)
    }

    public static func isFileLike(_ subject: String) -> Bool { looksLikePath(subject) }

    private static func afterNoun(_ subject: String) -> String? {
        guard let space = subject.firstIndex(where: { $0.isWhitespace }) else { return nil }
        let value = subject[subject.index(after: space)...].trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'«»`"))
        return value.isEmpty ? nil : value
    }

    private static func noteName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.lowercased().hasSuffix(".md"),
              !trimmed.contains("/"), URL(fileURLWithPath: trimmed).pathExtension.isEmpty else { return trimmed }
        return trimmed + ".md"
    }

    private static let fileExtensions: Set<String> = [
        "txt", "md", "markdown", "pdf", "png", "jpg", "jpeg", "gif", "heic", "tif", "tiff",
        "webp", "bmp", "doc", "docx", "pages", "odt", "rtf", "csv", "tsv", "json", "xml",
        "yaml", "yml", "log", "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar",
        "mp3", "m4a", "wav", "aiff", "mp4", "mov", "m4v", "avi", "epub",
        "sh", "command", "scpt", "workflow", "terminal", "app",
    ]

    private static func looksLikePath(_ subject: String) -> Bool {
        let value = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("/") || value.hasPrefix("~/") || value.contains("/") { return true }
        let extensionPart = URL(fileURLWithPath: value).pathExtension.lowercased()
        return !extensionPart.isEmpty && !value.contains(" ") && fileExtensions.contains(extensionPart)
    }
}
