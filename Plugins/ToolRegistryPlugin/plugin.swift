import Foundation
import PackagePlugin

@main
struct ToolRegistryPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let source = target as? SourceModuleTarget else { return [] }
        let files = source.sourceFiles(withSuffix: "swift").map(\.url).filter { url in
            let parts = url.pathComponents
            guard parts.count >= 3 else { return false }
            return parts[parts.count - 3] == "Tools" && url.deletingPathExtension().lastPathComponent == parts[parts.count - 2]
        }.sorted { $0.path < $1.path }
        let output = context.pluginWorkDirectoryURL.appendingPathComponent("GeneratedToolRegistry.swift")
        let importCore = target.name == "RebeccAICore" ? "no" : "yes"
        return [.buildCommand(
            displayName: "Generate tool registry for \(target.name)",
            executable: try context.tool(named: "ToolRegistryGenerator").url,
            arguments: [output.path, importCore] + files.map(\.path),
            inputFiles: files,
            outputFiles: [output]
        )]
    }
}
