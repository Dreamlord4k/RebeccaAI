import Foundation

public enum ToolPlan {
    public static func names(for text: String) -> Set<String> {
        names(for: text, registry: .builtins)
    }

    public static func names(for text: String, registry: ToolRegistry) -> Set<String> {
        let value = text.lowercased()
        let opening = CommandVerb.containsOpening(value)
        let presentation = CommandVerb.containsPresentation(value)
        return Set(registry.tools.values.compactMap { tool in
            let definition = tool.definition
            let keyword = (definition.routingKeywords + definition.routingTargetNouns).contains { !$0.isEmpty && value.contains($0.lowercased()) }
            guard (!definition.routingRequiresOpening || presentation) &&
                    (keyword || (opening && definition.routingOnOpening)) else { return nil }
            return definition.name
        })
    }
}
