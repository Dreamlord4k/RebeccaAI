import AppKit
import RebeccAICore
import SwiftUI

private func rgb(_ color: Color) -> (r: Double, g: Double, b: Double, a: Double) {
    guard let value = NSColor(color).usingColorSpace(.sRGB) else { return (0, 0, 0, 1) }
    return (value.redComponent, value.greenComponent, value.blueComponent, value.alphaComponent)
}

private func luminance(_ color: Color) -> Double {
    let value = rgb(color)
    func channel(_ component: Double) -> Double {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(value.r) + 0.7152 * channel(value.g) + 0.0722 * channel(value.b)
}

private func composite(_ foreground: Color, over background: Color) -> Color {
    let fg = rgb(foreground), bg = rgb(background)
    return Color(red: fg.r * fg.a + bg.r * (1 - fg.a),
                 green: fg.g * fg.a + bg.g * (1 - fg.a),
                 blue: fg.b * fg.a + bg.b * (1 - fg.a))
}

private func contrast(_ first: Color, _ second: Color) -> Double {
    let foreground = composite(first, over: second)
    let a = luminance(foreground), b = luminance(second)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
}

private func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
    exit(1)
}

@main
struct ContrastChecks {
    @MainActor static func main() {
        let theme = InterfaceTheme(palette: nil)
        let checks: [(String, Double)] = [
            ("text / background", contrast(theme.text, theme.background)),
            ("secondary text / background", contrast(theme.secondaryText, theme.background)),
            ("field text / field background", contrast(theme.text, theme.fieldBackground)),
            ("secondary text / field background", contrast(theme.secondaryText, theme.fieldBackground)),
            ("primary / background", contrast(theme.primary, theme.background)),
            ("telemetry / background", contrast(theme.telemetry, theme.background)),
            ("error / background", contrast(theme.errorText, theme.background)),
            ("warning / background", contrast(theme.warningText, theme.background)),
            ("text / selection", contrast(theme.text, composite(theme.selection, over: theme.fieldBackground))),
            ("stress 0 / background", contrast(theme.stressAccent(0), theme.background)),
            ("stress 1 / background", contrast(theme.stressAccent(1), theme.background)),
            ("stress 2 / background", contrast(theme.stressAccent(2), theme.background)),
            ("stress 3 / background", contrast(theme.stressAccent(3), theme.background)),
            ("stress 4 / background", contrast(theme.stressAccent(4), theme.background)),
        ]
        let panelOnLight = composite(theme.background.opacity(0.94), over: .white)
        let panelOnDark = composite(theme.background.opacity(0.94), over: .black)
        let alternateData = Data(##"{"primary":"#A5D8FF","secondary":"#FFB86C","danger":"#FF5555","background":"#17202A"}"##.utf8)
        let alternate = try? JSONDecoder().decode(CharacterPalette.self, from: alternateData)
        let alternateTheme = InterfaceTheme(palette: alternate)
        let alternateChecks: [(String, Double)] = [
            ("text / panel over light desktop", contrast(theme.text, panelOnLight)),
            ("text / panel over dark desktop", contrast(theme.text, panelOnDark)),
            ("alternate text / background", contrast(alternateTheme.text, alternateTheme.background)),
            ("alternate primary / background", contrast(alternateTheme.primary, alternateTheme.background)),
            ("alternate telemetry / background", contrast(alternateTheme.telemetry, alternateTheme.background)),
            ("alternate error / background", contrast(alternateTheme.errorText, alternateTheme.background)),
        ]
        for (name, ratio) in checks + alternateChecks {
            guard ratio >= 4.5 else { fail("\(name) = \(String(format: "%.2f", ratio)):1") }
            print("PASS: \(name) = \(String(format: "%.2f", ratio)):1")
        }
        if Redesign.enabled {
            let t=DesignTokens.current
            for name in ["case","statusStrip","thread","foot","sidebar","raised"] {
                let bg=t.color("color.surface."+name)
                let ratio=contrast(t.legibleDim(over:bg),bg)
                guard ratio >= 4.5 else { fail("dim role on \(name) = \(ratio)") }
                print("PASS: dim role on \(name) = \(String(format:"%.2f",ratio)):1")
            }
        }
        guard rgb(theme.fieldBackground).a == 1 else { fail("field background is not opaque") }
        print("PASS: typography contrast and opaque field backgrounds")
    }
}
