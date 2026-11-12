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
    /// Declarative domain hints. They rank groups for the optional B mode and
    /// never grant authority; an empty or too-broad hint set expands to A.
    public static let groupHints: [ToolGroup: [String]] = [
        .files: ["файл", "папк", "каталог", "директори", "заметк", "документ", "текст", ".md", ".txt"],
        .system: ["процесс", "нагруз", "памят", "озу", "cpu", "ram", "диск", "батаре", "заряд", "температур"],
        .applications: ["прилож", "программ", "актив", "установлен"],
        .web: ["http", "https", "сайт", "ссылк", "браузер", "страниц", "youtube", "ютуб"],
        .obsidian: ["obsidian", "daily", "дневник", "ежедневн", "vault", "хранилищ", "заметк"],
        .shell: ["shell", "терминал", "команд", "скрипт"],
        .memory: ["памят"],
        .math: ["матем", "вычисл", "посчита", "сколько будет", "интеграл", "производн",
                "предел", "матриц", "определител", "ранг", "факториз", "упрости",
                "разложи", "уравнен"],
        .reminders: ["напомн", "напомин", "дедлайн", "срок", "календар"],
        .tasks: ["задач", "to-do", "todo", "список задач", "галочк"],
    ]

    public static func names(mode: ToolSelectionMode, registry: ToolRegistry,
                             context: ToolContext, route: RequestIntent,
                             text: String, legacyPlan: Set<String>) -> Set<String> {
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
            switch route {
            case .conversation:
                return []
            case .question:
                return legacyPlan.filter { visible.contains($0) && registry.tools[$0]?.definition.risk == .read }
            case .action, .unclear:
                break
            }
            let masked = ToolAuthorization.maskQuotes(text).lowercased()
            let hinted = Set(ToolGroup.allCases.filter { group in
                (groupHints[group] ?? []).contains { masked.contains($0) }
            })
            let groupsInRegistry = Set(registry.tools.values.compactMap(\.definition.selectionGroup))
            let chosen: Set<ToolGroup>
            if hinted.isEmpty || hinted.count > 3 {
                chosen = groupsInRegistry
            } else {
                var expanded = hinted
                for tool in registry.tools.values where tool.definition.modelVisible {
                    guard let group = tool.definition.selectionGroup, hinted.contains(group) else { continue }
                    expanded.formUnion(tool.definition.selectionDependencies)
                }
                chosen = expanded
            }
            let names = Set(registry.tools.values.compactMap { tool -> String? in
                guard tool.definition.modelVisible, visible.contains(tool.definition.name) else { return nil }
                guard let group = tool.definition.selectionGroup else {
                    return chosen == groupsInRegistry ? tool.definition.name : nil
                }
                return chosen.contains(group) ? tool.definition.name : nil
            })
            // A hint set that selects nothing usable is uncertainty, not a
            // silent empty shortlist. Expand to the full applicable set.
            return names.isEmpty ? visible : names
        }
    }

    /// Continuation uses the original task's typed effects, not the old
    /// keyword plan. Read helpers stay available for versioning and target
    /// confirmation.
    public static func taskNames(registry: ToolRegistry, context: ToolContext,
                                 effects: Set<ToolAuthorityRule>) -> Set<String> {
        let visible = registry.tools.values.filter {
            $0.definition.modelVisible && isAvailable($0.definition, context: context)
        }
        var names = Set(visible.filter { effects.contains($0.definition.authorityRule) }.map(\.definition.name))
        if !effects.isDisjoint(with: [.fileWrite, .directoryWrite, .openFile, .reveal, .dailyNote]) {
            names.formUnion(visible.filter { tool in
                tool.definition.risk == .read && tool.definition.fields.contains {
                    $0.name == "path" || $0.name == "query"
                }
            }.map(\.definition.name))
        }
        if effects.contains(.fileWrite) {
            names.formUnion(visible.filter { $0.definition.authorityRule == .fileWrite }.map(\.definition.name))
        }
        if effects.contains(.directoryWrite) {
            names.formUnion(visible.filter { $0.definition.authorityRule == .directoryWrite }.map(\.definition.name))
        }
        return names.isEmpty ? Set(visible.map(\.definition.name)) : names
    }

    private static func isAvailable(_ definition: ToolDefinition, context: ToolContext) -> Bool {
        switch definition.name {
        case "daily_note", "obsidian_open":
            guard let vault = context.obsidian else { return false }
            return !vault.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !vault.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case "reminders_list", "reminders_manage":
            return context.reminders != nil
        case "tasks_list", "tasks_manage":
            return context.tasks != nil
        default:
            return true
        }
    }
}
