import AppKit

/// In-process inspection of our fixture's own accessibility subtree; no AX
/// permission, external app inspection or system preference changes are needed.
@MainActor
enum NativeAccessibilityAudit {
    static func nodes(in root: Any) -> [[String: String]] {
        var seen = Set<ObjectIdentifier>()
        func visit(_ object: Any, depth: Int) -> [[String: String]] {
            guard depth < 32, let element = object as? any NSAccessibilityProtocol else { return [] }
            guard seen.insert(ObjectIdentifier(element)).inserted else { return [] }
            var result: [[String: String]] = []
            let role = element.accessibilityRole()?.rawValue ?? ""
            let label = element.accessibilityLabel() ?? ""
            let value = element.accessibilityValue() as? String ?? ""
            if !role.isEmpty || !label.isEmpty || !value.isEmpty {
                result.append(["role": role, "label": label, "value": value])
            }
            for child in element.accessibilityChildren() ?? [] { result += visit(child, depth: depth + 1) }
            return result
        }
        return visit(root, depth: 0)
    }
}
