import Foundation

public enum DesktopFileError: Error, LocalizedError, Sendable {
    case invalidPath, unsupportedType, changed, unavailable, approvalRequired
    public var errorDescription: String? {
        switch self {
        case .invalidPath: "Укажите существующий абсолютный путь."
        case .unsupportedType: "Этот тип файла нельзя открыть указанным способом."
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
        let verb = reveal ? "Показать в Finder" : "Открыть файл"
        return PreparedToolAction(preview: "\(verb):\n\(target.resolvedPath)") {
            try Task.checkCancellation()
            try boundary?.revalidate()
            try target.revalidate()
            try Task.checkCancellation()
            if reveal { try await desktop.revealInFinder(at: target.resolvedPath) }
            else { try await desktop.openFile(at: target.resolvedPath) }
            return .object([reveal ? "revealed" : "opened": .boolean(true)])
        }
    }
}
