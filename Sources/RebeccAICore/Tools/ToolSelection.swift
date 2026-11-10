import Foundation

/// Schema presentation mode. It is not a permission boundary and has no UI
/// switch: production uses one mode, tests may compare modes explicitly.
public enum ToolSelectionMode: String, Sendable {
    /// All model-visible tools that are applicable to the current context.
    case all
    /// The pre-R1.05 keyword plan. Kept for deterministic comparison tests.
    case legacy
    /// Declarative groups with dependencies; implemented in R1.06.
    case groups
}

public enum ToolSelector {
    public static func names(mode: ToolSelectionMode, registry: ToolRegistry,
                             context: ToolContext, route: RequestIntent,
                             legacyPlan: Set<String>) -> Set<String> {
        let visible = Set(registry.tools.values.filter {
            $0.definition.modelVisible && isAvailable($0.definition, context: context)
        }.map(\.definition.name))
        switch mode {
        case .all:
            switch route {
            case .conversation: return []
            case .question: return legacyPlan.intersection(visible).filter {
                registry.tools[$0]?.definition.risk == .read
            }
            case .action, .unclear: return visible
            }
        case .legacy:
            switch route {
            case .conversation: return []
            case .question: return legacyPlan.filter { visible.contains($0) && registry.tools[$0]?.definition.risk == .read }
            case .unclear: return visible
            case .action: return legacyPlan.intersection(visible)
            }
        case .groups:
            // Filled in by R1.06. Until then the comparison mode must not hide
            // tools silently; use the full set.
            return visible
        }
    }

    private static func isAvailable(_ definition: ToolDefinition, context: ToolContext) -> Bool {
        switch definition.name {
        case "daily_note", "obsidian_open":
            guard let vault = context.obsidian else { return false }
            return !vault.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !vault.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return true
        }
    }
}
