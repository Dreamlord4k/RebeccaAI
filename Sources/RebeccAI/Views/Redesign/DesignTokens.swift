import AppKit
import SwiftUI

enum Redesign {
    static var enabled: Bool { isEnabled(arguments: CommandLine.arguments) }
    static func isEnabled(arguments: [String]) -> Bool {
        arguments.contains("--ui-redesign") || (arguments.contains("--ui-gallery") && arguments.contains("--redesign"))
    }
}

enum DesignTokenError: Error { case unsupportedVersion, invalidValue(String) }

/// The packaged JSON is the only numeric/color source for the redesigned UI.
@MainActor
final class DesignTokens {
    static let current: DesignTokens = {
        do { return try DesignTokens(data: Data(contentsOf: resource("rebeccai.tokens.json"))) }
        catch { preconditionFailure("Frozen UI resources are missing or invalid: \(error)") }
    }()
    private let root: [String: Any]

    init(data: Data) throws {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DesignTokenError.invalidValue("root")
        }
        guard (json["meta"] as? [String: Any])?["version"] as? Int == 8 else {
            throw DesignTokenError.unsupportedVersion
        }
        root = json
    }

    func value(_ path: String) -> Any? {
        path.split(separator: ".").reduce(root as Any?) { current, key in
            (current as? [String: Any])?[String(key)]
        }
    }
    func number(_ path: String) -> CGFloat {
        guard let result = value(path) as? NSNumber, result.doubleValue.isFinite else {
            preconditionFailure("Invalid numeric design token: \(path)")
        }
        return CGFloat(result.doubleValue)
    }
    func rowHeight(_ window: String, _ row: String) -> CGFloat {
        guard let rows = value("windows.\(window).rows") as? [[String: Any]],
              let match = rows.first(where: { $0["name"] as? String == row }),
              let height = match["h"] as? NSNumber else {
            preconditionFailure("Invalid fixed row: \(window).\(row)")
        }
        return CGFloat(height.doubleValue)
    }
    func string(_ path: String) -> String {
        guard let result = value(path) as? String else { preconditionFailure("Invalid string token: \(path)") }
        return result
    }
    func size(_ path: String) -> CGSize {
        guard let values = value(path) as? [NSNumber], values.count == 2 else {
            preconditionFailure("Invalid size token: \(path)")
        }
        return CGSize(width: values[0].doubleValue, height: values[1].doubleValue)
    }
    func color(_ path: String) -> Color { Self.color(hex: string(path)) }
    /// Reuse the frozen dim tone only where it clears normal-text contrast.
    func legibleDim(over background:Color)->Color {
        let dim=color("color.text.dim"), secondary=color("color.text.secondary")
        return Self.ratio(dim,background) >= 4.5 ? dim : Self.ratio(secondary,background) >= 4.5 ? secondary : color("color.text.primary")
    }
    private static func ratio(_ foreground:Color,_ background:Color)->Double {
        guard let fg=NSColor(foreground).usingColorSpace(.sRGB),let bg=NSColor(background).usingColorSpace(.sRGB) else { return 0 }
        func l(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->Double {
            func c(_ v:CGFloat)->Double { v <= 0.04045 ? Double(v)/12.92 : pow((Double(v)+0.055)/1.055,2.4) }
            return 0.2126*c(r)+0.7152*c(g)+0.0722*c(b)
        }
        let a=fg.alphaComponent
        let front=l(fg.redComponent*a+bg.redComponent*(1-a),fg.greenComponent*a+bg.greenComponent*(1-a),fg.blueComponent*a+bg.blueComponent*(1-a))
        let back=l(bg.redComponent,bg.greenComponent,bg.blueComponent)
        return (max(front,back)+0.05)/(min(front,back)+0.05)
    }
    static func color(hex: String) -> Color {
        let digits = hex.dropFirst()
        guard hex.first == "#", [6, 8].contains(digits.count), let raw = UInt64(digits, radix: 16) else {
            preconditionFailure("Invalid token color: \(hex)")
        }
        let rgb = digits.count == 8 ? raw >> 8 : raw
        let alpha = digits.count == 8 ? Double(raw & 255) / 255 : 1
        return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255, opacity: alpha)
    }
    static func resource(_ file: String) -> URL {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("design/\(file)"),
           FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        return sourceRoot.appendingPathComponent("design/tokens/\(file)")
    }
    static var sourceRoot: URL {
        var result = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { result.deleteLastPathComponent() }
        return result
    }
}
