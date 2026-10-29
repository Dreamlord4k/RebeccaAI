import RebeccAICore

private struct FakeSearch: FileSearchPort {
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult {
        FileSearchResult(paths: query == "несуществующее" ? [] : ["/tmp/Тестовый файл.txt"], truncated: limit == 1)
    }
}

func fileSearchChecks() async -> [(String, Bool)] {
    let expression = try? SpotlightQuery.expression("файл \"*?\\")
    let expected = "kMDItemFSName == \"*файл \\\"\\*\\?\\\\*\"cd"
    let tool = ToolRegistry.builtins.tools["find_files"]
    let args = try? tool?.definition.validate(["query": .string("Тестовый файл"), "limit": .integer(1)])
    let empty = try? tool?.definition.validate(["query": .string("несуществующее")])
    let invalidLimit = (try? tool?.definition.validate(["query": .string("x"), "limit": .integer(101)])) == nil
    let result: ToolValue?
    if let tool, let args { result = try? await tool.run(args, ToolContext(files: FakeSearch())) } else { result = nil }
    let emptyResult: ToolValue?
    if let tool, let empty { emptyResult = try? await tool.run(empty, ToolContext(files: FakeSearch())) } else { emptyResult = nil }
    var unavailable = false
    if let tool, let args {
        do { _ = try await tool.run(args, ToolContext()) } catch FileSearchError.unavailable { unavailable = true } catch {}
    }
    return [
        ("Spotlight escapes query metacharacters", expression == expected),
        ("filename match treats wildcards literally", SpotlightQuery.matches(path: "/tmp/a*b.txt", query: "a*b")
            && !SpotlightQuery.matches(path: "/tmp/axb.txt", query: "a*b")),
        ("invalid control and blank queries rejected", (try? SpotlightQuery.expression("\0")) == nil
            && (try? SpotlightQuery.expression("  ")) == nil),
        ("Cyrillic and spaces match by filename", SpotlightQuery.matches(path: "/tmp/Тестовый файл.txt", query: "тестовый файл")),
        ("search tool returns bounded results and truncation", result == .object([
            "paths": .array([.string("/tmp/Тестовый файл.txt")]), "truncated": .boolean(true)
        ]) && invalidLimit),
        ("empty results and unavailable port are explicit", emptyResult == .object([
            "paths": .array([]), "truncated": .boolean(false)
        ]) && unavailable),
    ]
}
