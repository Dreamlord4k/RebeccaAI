import Foundation

public struct ToolValidationError: Error, LocalizedError, Equatable, Sendable {
    public let field: String
    public let reason: String
    public init(field: String, reason: String) { self.field = field; self.reason = reason }
    public var errorDescription: String? { "Недопустимый параметр \(field)." }
}

extension ToolDefinition {
    public func definitionErrors() -> [String] {
        var errors: [String] = []
        if !isIdentifier(name) { errors.append("invalid name") }
        if description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors.append("empty description") }
        if authorityRule == .shell && risk != .shell { errors.append("shell authority requires shell risk") }
        if authorityRule != .explicitApproval && authorityRule != .shell && risk != .write {
            errors.append("effect authority requires write risk")
        }
        if Set(fields.map(\.name)).count != fields.count { errors.append("duplicate parameter") }
        for field in fields {
            if !isParameterIdentifier(field.name) || field.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("invalid parameter: \(field.name)")
            }
            if field.minimum?.isFinite == false || field.maximum?.isFinite == false ||
                (field.minimum != nil && field.maximum != nil && field.minimum! > field.maximum!) ||
                (field.minLength ?? 0) < 0 || (field.maxLength ?? 0) < 0 ||
                (field.minLength != nil && field.maxLength != nil && field.minLength! > field.maxLength!) ||
                ((field.minimum != nil || field.maximum != nil) && ![.integer, .number].contains(field.type)) ||
                ((field.minLength != nil || field.maxLength != nil) && field.type != .string) ||
                (field.allowedValues != nil && (field.type != .string || field.allowedValues!.isEmpty || Set(field.allowedValues!).count != field.allowedValues!.count)) {
                errors.append("invalid constraints: \(field.name)")
            }
        }
        if risk == .shell && !fields.contains(where: { $0.name == "explanation" && $0.type == .string && $0.required }) {
            errors.append("shell requires explanation")
        }
        if (risk != .write && !automaticApprovalSources.isEmpty) ||
            !automaticApprovalSources.isSubset(of: [.llm, .userSelection, .historySelection]) {
            errors.append("invalid automatic approval sources")
        }
        if (routingKeywords + routingTargetNouns).contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            errors.append("empty routing keyword")
        }
        if let ui, ui.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            Set(ui.fieldLabels.keys) != Set(fields.map(\.name)) ||
            ui.fieldLabels.values.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            errors.append("invalid UI")
        }
        return errors
    }

    public func validate(_ values: [String: ToolValue]) throws -> ToolArguments {
        let known = Set(fields.map(\.name))
        if let extra = values.keys.sorted().first(where: { !known.contains($0) }) {
            throw ToolValidationError(field: extra, reason: "unknown parameter")
        }
        for field in fields {
            guard let value = values[field.name] else {
                if field.required { throw ToolValidationError(field: field.name, reason: "required") }
                continue
            }
            switch (field.type, value) {
            case (.string, .string(let text)):
                let count = text.unicodeScalars.count
                if count < (field.minLength ?? 0) || count > (field.maxLength ?? Int.max) {
                    throw ToolValidationError(field: field.name, reason: "length out of range")
                }
                if let allowed = field.allowedValues, !allowed.contains(text) {
                    throw ToolValidationError(field: field.name, reason: "invalid choice")
                }
            case (.integer, .integer(let number)):
                try validateNumber(Double(number), field: field)
            case (.number, .number(let number)):
                try validateNumber(number, field: field)
            case (.number, .integer(let number)):
                try validateNumber(Double(number), field: field)
            case (.boolean, .boolean): break
            default: throw ToolValidationError(field: field.name, reason: "wrong type")
            }
        }
        return ToolArguments(values)
    }

    private func validateNumber(_ value: Double, field: ToolField) throws {
        if !value.isFinite || value < (field.minimum ?? -.infinity) || value > (field.maximum ?? .infinity) {
            throw ToolValidationError(field: field.name, reason: "number out of range")
        }
    }
}

private func isIdentifier(_ text: String) -> Bool {
    text.range(of: "^[a-z][a-z0-9_]{0,63}$", options: .regularExpression) != nil
}

private func isParameterIdentifier(_ text: String) -> Bool {
    text.range(of: "^[a-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil
}
