import Foundation

// rebeccai-tool: FindFilesTool
public enum FindFilesTool: Tool {
    public static let definition = ToolDefinition(
        name: "find_files", description: "Find files by a literal part of their name using Spotlight.",
        fields: [
            ToolField(name: "query", description: "Literal text to find in the file name.", type: .string,
                      minLength: 1, maxLength: 200),
            ToolField(name: "limit", description: "Maximum results, from 1 to 100; default 20.", type: .integer,
                      required: false, minimum: 1, maximum: 100),
        ], risk: .read, selectionGroup: .files, routingKeywords: ["файл", "папк", "каталог", "текст", "заметк", "daily", "obsidian", ".md", ".txt"], ui: ToolUI(title: "Найти файлы", fieldLabels: ["query": "Часть имени файла", "limit": "Количество (1–100)"])
    )
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let files = context.files, case let .string(query)? = arguments.values["query"] else {
            throw FileSearchError.unavailable
        }
        _ = try SpotlightQuery.expression(query)
        let limit: Int
        if case let .integer(value)? = arguments.values["limit"] { limit = value } else { limit = 20 }
        let result = try await files.findFiles(query: query, limit: limit)
        let paths: [String]
        if let boundary = context.vaultBoundary {
            let prefix = boundary.resolvedPath == "/" ? "/" : boundary.resolvedPath + "/"
            paths = result.paths.filter { path in
                let resolved = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
                return resolved == boundary.resolvedPath || resolved.hasPrefix(prefix)
            }
        } else {
            paths = result.paths
        }
        return .object(["paths": .array(paths.map { .string($0) }), "truncated": .boolean(result.truncated)])
    }
}
