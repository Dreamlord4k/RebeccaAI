import Foundation

public enum ToolPlan {
    public static func names(for text: String) -> Set<String> {
        names(for: text, registry: .builtins)
    }

    public static func names(for text: String, registry: ToolRegistry) -> Set<String> {
        let value = text.lowercased()
        let opening = CommandVerb.containsOpening(value)
        let presentation = CommandVerb.containsPresentation(value)
        let command = CommandVerb.executionSubject(value)
        let writing = CommandVerb.startsWriting(value)
        return Set(registry.tools.values.compactMap { tool in
            let definition = tool.definition
            let keyword = (definition.routingKeywords + definition.routingTargetNouns).contains { !$0.isEmpty && value.contains($0.lowercased()) }
            let startsWithExecutable = command?.range(of: #"^[`\"']?[a-zA-Z0-9_./-]+(?:\s|$|[`\"'])"#, options: .regularExpression) != nil
            let explicitCommand = command != nil && (keyword || startsWithExecutable)
            guard (!definition.routingRequiresOpening || presentation) &&
                    (!definition.routingRequiresCommand || explicitCommand) &&
                    (keyword || (opening && definition.routingOnOpening) || (explicitCommand && definition.routingOnCommand) || (writing && definition.routingOnWriting)) else { return nil }
            return definition.name
        })
    }
}
