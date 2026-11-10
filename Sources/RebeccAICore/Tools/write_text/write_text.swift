import Foundation
import Darwin
import CryptoKit

// rebeccai-tool: GeneralTextWriteTool
public enum GeneralTextWriteTool: Tool {
    public static let definition = ToolDefinition(name: "write_text", description: "Create or edit UTF-8 text; append=true appends exactly. New files need no version; existing files require version.", fields: [
        ToolField(name: "path", description: "Absolute file path in an existing directory.", type: .string, minLength: 1, maxLength: 4096),
        ToolField(name: "text", description: "New content, replacement text, or exact append text.", type: .string, maxLength: 65536),
        ToolField(name: "version", description: "SHA-256 from read_text; required for existing files and append.", type: .string, required: false, minLength: 64, maxLength: 64),
        ToolField(name: "search", description: "Exact text to replace once.", type: .string, required: false, minLength: 1, maxLength: 65536),
        ToolField(name: "append", description: "Exact append; requires version; include newline in text for a new line.", type: .boolean, required: false),
    ], risk: .write, selectionGroup: .files, routingKeywords: ["файл", "папк", "каталог", "текст", "заметк", "daily", "obsidian", ".md", ".txt"], routingOnWriting: true, automaticApprovalSources: [.llm], requiredWriteTarget: .file, authorityRule: .fileWrite, ui: ToolUI(title: "Записать текст", fieldLabels: ["path": "Путь", "text": "Текст", "version": "Версия", "search": "Что заменить", "append": "Добавить"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(path)? = arguments.values["path"], case let .string(text)? = arguments.values["text"] else { throw WriteTextError.invalidPath }
        let boundary = context.vaultBoundary
        let parent: FileTarget?
        if let boundary {
            let value = try FileTarget.resolve(URL(fileURLWithPath: path).deletingLastPathComponent().path, allowDirectory: true)
            let prefix = boundary.resolvedPath == "/" ? "/" : boundary.resolvedPath + "/"
            guard value.resolvedPath == boundary.resolvedPath || value.resolvedPath.hasPrefix(prefix) else { throw ObsidianError.outsideVault }
            try boundary.revalidate()
            parent = value
        } else { parent = nil }
        let version: String?
        if case let .string(value)? = arguments.values["version"] { version = value } else { version = nil }
        let search: String?
        if case let .string(value)? = arguments.values["search"] { search = value } else { search = nil }
        let append = arguments.values["append"] == .boolean(true)
        guard version != nil || search == nil else { throw WriteTextError.changed }
        if append {
            guard version != nil else { throw WriteTextError.appendRequiresVersion }
            guard search == nil else { throw WriteTextError.appendWithSearch }
        }
        var output = text
        if let version {
            let data: Data
            do { data = try readExisting(path) }
            catch WriteTextError.io(let code) where code == ENOENT { throw WriteTextError.appendTargetMissing }
            guard data.count <= 65_536, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == version,
                  let original = String(data: data, encoding: .utf8) else { throw WriteTextError.changed }
            if append {
                // Append is exact: no separator, newline or normalization is added.
                output = original + text
            } else if let search {
                let matches = original.components(separatedBy: search)
                guard matches.count == 2 else { throw TextEditError.noUniqueMatch }
                output = matches[0] + text + matches[1]
            }
        }
        let plan = try PreparedTextWrite.prepare(path: path, text: output, overwrite: version != nil, allowOtherText: true)
        let preview = append ? "Добавить текст:\n\(plan.preview)" : plan.preview
        if let version {
            let data = try readExisting(path)
            guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == version else { throw WriteTextError.changed }
        }
        let expected = Data(output.utf8)
        return PreparedToolAction(preview: preview) {
            try boundary?.revalidate()
            try parent?.revalidate()
            let count = try plan.write()
            guard try readExisting(path) == expected else { throw WriteTextError.changed }
            return .object(["path": .string(path), "bytes": .integer(count), "verified": .boolean(true)])
        }
    }
    private static func readExisting(_ path: String) throws -> Data {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw WriteTextError.io(errno) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw WriteTextError.unsupported }
        guard info.st_size <= 65_536 else { throw WriteTextError.tooLarge }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 { if errno == EINTR { continue }; throw WriteTextError.io(errno) }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= 65_536 else { throw WriteTextError.tooLarge }
        }
        return data
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}

public enum TextEditError: Error, LocalizedError {
    case noUniqueMatch
    public var errorDescription: String? { "Текст для замены не найден или встречается больше одного раза; файл не изменён." }
}
