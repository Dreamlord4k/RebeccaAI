import Darwin
import Foundation

public enum DesktopFileError: Error, LocalizedError, Sendable {
    case invalidPath, unsupportedType, unsafeType(String), changed, unavailable, approvalRequired
    public var errorDescription: String? {
        switch self {
        case .invalidPath: "Укажите существующий абсолютный путь."
        case .unsupportedType: "Этот тип файла нельзя открыть указанным способом."
        case .unsafeType(let reason): "Нельзя автоматически открыть файл: \(reason). Откройте его вручную в редакторе или запросите запуск через shell с подтверждением."
        case .changed: "Цель изменилась после подтверждения. Повторите действие."
        case .unavailable: "Открытие файлов недоступно."
        case .approvalRequired: "Для действия требуется подтверждение."
        }
    }
}

public struct FileTarget: Equatable, Sendable {
    public let originalPath: String
    public let resolvedPath: String
    public let device: UInt64
    public let inode: UInt64
    public let isDirectory: Bool

    public static func resolve(_ path: String, allowDirectory: Bool) throws -> FileTarget {
        guard path.hasPrefix("/"), !path.utf8.contains(0), path.utf8.count <= 4096 else {
            throw DesktopFileError.invalidPath
        }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        let attributes: [FileAttributeKey: Any]
        do { attributes = try FileManager.default.attributesOfItem(atPath: resolved) }
        catch { throw DesktopFileError.invalidPath }
        guard let type = attributes[.type] as? FileAttributeType,
              type == .typeRegular || (allowDirectory && type == .typeDirectory),
              let device = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
              let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value else {
            throw DesktopFileError.unsupportedType
        }
        return FileTarget(originalPath: path, resolvedPath: resolved, device: device, inode: inode,
                          isDirectory: type == .typeDirectory)
    }

    public func revalidate() throws {
        guard let current = try? Self.resolve(originalPath, allowDirectory: isDirectory), current == self else {
            throw DesktopFileError.changed
        }
    }
}

public enum DesktopFileSafety: Equatable, Sendable {
    case safeDocument
    case unsafe(String)
}

public enum DesktopFilePolicy {
    // Only document-like types are opened automatically. Code, scripts, installers,
    // bundles and unknown extensions require a manual editor/shell decision.
    private static let safeExtensions: Set<String> = [
        "txt", "md", "markdown", "rtf", "csv", "tsv", "json", "xml", "yaml", "yml",
        "log", "pdf", "doc", "docx", "pages", "odt", "epub",
        "png", "jpg", "jpeg", "gif", "heic", "tif", "tiff", "webp", "bmp",
        "mp3", "m4a", "wav", "aiff", "aif", "mp4", "mov", "m4v", "avi",
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "webloc",
    ]

    public static func inspect(_ target: FileTarget) throws -> DesktopFileSafety {
        guard !target.isDirectory else { return .unsafe("это папка, а не документ") }
        let fd = open(target.resolvedPath, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw DesktopFileError.invalidPath }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              UInt64(info.st_dev) == target.device, UInt64(info.st_ino) == target.inode else {
            throw DesktopFileError.changed
        }
        if info.st_mode & 0o111 != 0 { return .unsafe("у файла выставлен исполняемый бит") }
        let ext = URL(fileURLWithPath: target.resolvedPath).pathExtension.lowercased()
        guard safeExtensions.contains(ext) else {
            return .unsafe(ext.isEmpty ? "у файла нет известного расширения" : "неизвестный тип .\(ext)")
        }
        var magic = [UInt8](repeating: 0, count: 8)
        let count = read(fd, &magic, magic.count)
        if count >= 2, magic[0] == 0x23, magic[1] == 0x21 {
            return .unsafe("содержимое является скриптом")
        }
        if count >= 4 {
            let value = UInt32(magic[0]) << 24 | UInt32(magic[1]) << 16 | UInt32(magic[2]) << 8 | UInt32(magic[3])
            let machOMagic: Set<UInt32> = [0xfeedface, 0xfeedfacf, 0xcefaedfe, 0xcffaedfe,
                                           0xcafebabe, 0xbebafeca, 0xcafebabf, 0xbfbafeca]
            if machOMagic.contains(value) { return .unsafe("содержимое является исполняемым файлом") }
        }
        return .safeDocument
    }
}

public protocol DesktopFilePort: Sendable {
    func openFile(at path: String) async throws
    func revealInFinder(at path: String) async throws
}

public enum DesktopFileAction {
    public static func prepare(arguments: ToolArguments, context: ToolContext, reveal: Bool) throws -> PreparedToolAction {
        guard let desktop = context.desktopFiles else { throw DesktopFileError.unavailable }
        guard case let .string(path)? = arguments.values["path"] else { throw DesktopFileError.invalidPath }
        let target = try FileTarget.resolve(path, allowDirectory: reveal)
        let boundary = context.vaultBoundary
        if let boundary {
            let prefix = boundary.resolvedPath == "/" ? "/" : boundary.resolvedPath + "/"
            guard target.resolvedPath.hasPrefix(prefix) else { throw ObsidianError.outsideVault }
            try boundary.revalidate()
        }
        if !reveal, case let .unsafe(reason) = try DesktopFilePolicy.inspect(target) {
            throw DesktopFileError.unsafeType(reason)
        }
        let verb = reveal ? "Показать в Finder" : "Открыть файл"
        return PreparedToolAction(preview: "\(verb):\n\(target.resolvedPath)") {
            try Task.checkCancellation()
            try boundary?.revalidate()
            try target.revalidate()
            if !reveal, case let .unsafe(reason) = try DesktopFilePolicy.inspect(target) {
                throw DesktopFileError.unsafeType(reason)
            }
            try Task.checkCancellation()
            if reveal { try await desktop.revealInFinder(at: target.resolvedPath) }
            else { try await desktop.openFile(at: target.resolvedPath) }
            return .object([reveal ? "revealed" : "opened": .boolean(true)])
        }
    }
}
