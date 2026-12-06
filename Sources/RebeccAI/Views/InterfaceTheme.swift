import RebeccAICore
import SwiftUI

@MainActor
struct InterfaceTheme {
    let primary: Color
    let secondary: Color
    let danger: Color
    let background: Color
    var telemetry: Color { primary }
    let text: Color
    let secondaryText: Color
    let fieldBackground: Color
    let fieldBorder: Color
    let fieldPlaceholder: Color
    var errorText: Color { danger }
    var warningText: Color { secondary }
    let disabledText: Color
    var selection: Color { primary.opacity(0.38) }

    func stressAccent(_ level: Int?) -> Color {
        level == nil || level == 0 ? primary : secondary
    }

    init(palette: CharacterPalette?) {
        let t = DesignTokens.current
        primary = t.color("color.accent.teal"); secondary = t.color("color.accent.coral")
        danger = t.color("color.semantic.error"); background = t.color("color.surface.case")
        text = t.color("color.text.primary"); secondaryText = t.color("color.text.secondary")
        fieldBackground = t.color("color.surface.well"); fieldBorder = t.color("color.line.mid")
        fieldPlaceholder = t.color("color.text.dim"); disabledText = t.color("color.text.dim")
    }
}

struct CutCornerShape: Shape {
    var cut: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let c = min(cut, rect.width / 2, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        path.addLines([CGPoint(x: rect.maxX, y: rect.minY),
                       CGPoint(x: rect.maxX, y: rect.maxY - c),
                       CGPoint(x: rect.maxX - c, y: rect.maxY),
                       CGPoint(x: rect.minX, y: rect.maxY),
                       CGPoint(x: rect.minX, y: rect.minY + c)])
        path.closeSubpath()
        return path
    }
}

struct InterfaceCard<Content: View>: View {
    let theme: InterfaceTheme
    let accent: Color?
    let glitch: CGFloat
    let content: Content

    init(theme: InterfaceTheme, accent: Color? = nil, glitch: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.theme = theme; self.accent = accent; self.glitch = glitch; self.content = content()
    }

    @ViewBuilder var body: some View {
        content.padding(12).frame(maxWidth:340,alignment:.leading)
                .panelSurface(fill:DesignTokens.current.color("color.surface.raised"))
    }
}

struct InterfaceButtonStyle: ButtonStyle {
    let color: Color
    var enabled = true
    @Environment(\.isEnabled) private var isEnabled

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let t=DesignTokens.current
            let colored=color == t.color("color.accent.teal") || color == t.color("color.accent.coral")
            TokenButtonStyle(danger:color == t.color("color.accent.coral"),neutral:!colored).makeBody(configuration:configuration)
                .environment(\.isEnabled,enabled && isEnabled)
    }
}
