import Foundation
import Darwin

// rebeccai-tool: CreateDirectoryTool
public enum CreateDirectoryTool: Tool {
    public static let definition = ToolDefinition(name: "create_directory", description: "Create one directory inside an existing parent directory. No existing item is replaced.", fields: [
        ToolField(name: "path", description: "Absolute path to the new directory; parent must exist.", type: .string, minLength: 1, maxLength: 4096),
    ], risk: .write, selectionGroup: .files, routingKeywords: ["файл", "папк", "каталог", "текст", "заметк", "daily", "obsidian", ".md", ".txt"], automaticApprovalSources: [.llm], requiredWriteTarget: .directory, authorityRule: .directoryWrite, ui: ToolUI(title: "Создать папку", fieldLabels: ["path": "Путь"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(path)? = arguments.values["path"], path.hasPrefix("/"), !path.utf8.contains(0) else { throw DesktopFileError.invalidPath }
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        guard !name.isEmpty, name != ".", name != ".." else { throw DesktopFileError.invalidPath }
        let parent = try FileTarget.resolve(url.deletingLastPathComponent().path, allowDirectory: true)
        guard parent.isDirectory else { throw DesktopFileError.invalidPath }
        let boundary = context.vaultBoundary
        if let boundary {
            let prefix = boundary.resolvedPath == "/" ? "/" : boundary.resolvedPath + "/"
            guard parent.resolvedPath == boundary.resolvedPath || parent.resolvedPath.hasPrefix(prefix) else { throw ObsidianError.outsideVault }
            try boundary.revalidate()
        }
        return PreparedToolAction(preview: "Создать папку: \(parent.resolvedPath)/\(name)") {
            try Task.checkCancellation()
            try boundary?.revalidate()
            try parent.revalidate()
            let fd = open(parent.resolvedPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard fd >= 0 else { throw WriteTextError.io(errno) }
            defer { close(fd) }
            var statInfo = stat()
            guard fstat(fd, &statInfo) == 0, UInt64(statInfo.st_dev) == parent.device, UInt64(statInfo.st_ino) == parent.inode else { throw DesktopFileError.changed }
            guard mkdirat(fd, name, 0o700) == 0 else {
                if errno == EEXIST { throw CreateDirectoryError.exists }
                throw WriteTextError.io(errno)
            }
            return .object(["path": .string(URL(fileURLWithPath: parent.resolvedPath).appendingPathComponent(name).path)])
        }
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}

public enum CreateDirectoryError: Error, LocalizedError, Sendable {
    case exists
    public var errorDescription: String? {
        switch self {
        case .exists: "Папка уже существует; существующий элемент не изменён."
        }
    }
}
