import RebeccAICore
import SwiftUI

@MainActor
struct InterfaceTheme {
    let primary: Color
    let secondary: Color
    let danger: Color
    let background: Color
    var telemetry: Color { Redesign.enabled ? primary : secondary }
    let text: Color
    let secondaryText: Color
    let fieldBackground: Color
    let fieldBorder: Color
    let fieldPlaceholder: Color
    var errorText: Color { Redesign.enabled ? danger : secondary }
    var warningText: Color { secondary }
    let disabledText: Color
    var selection: Color { primary.opacity(0.38) }

    func stressAccent(_ level: Int?) -> Color {
        level == nil || level == 0 ? primary : secondary
    }

    init(palette: CharacterPalette?) {
        if Redesign.enabled {
            let t = DesignTokens.current
            primary = t.color("color.accent.teal"); secondary = t.color("color.accent.coral")
            danger = t.color("color.semantic.error"); background = t.color("color.surface.case")
            text = t.color("color.text.primary"); secondaryText = t.color("color.text.secondary")
            fieldBackground = t.color("color.surface.well"); fieldBorder = t.color("color.line.mid")
            fieldPlaceholder = t.color("color.text.dim"); disabledText = t.color("color.text.dim")
            return
        }
        text = .white; secondaryText = .white.opacity(0.78)
        fieldBackground = Color(red: 0.055, green: 0.07, blue: 0.11)
        fieldBorder = .white.opacity(0.30); fieldPlaceholder = .white.opacity(0.62)
        disabledText = .white.opacity(0.46)
        primary = Self.color(palette?.primary, fallback: 0x8fe8f2)
        secondary = Self.color(palette?.secondary, fallback: 0xff7866)
        danger = secondary
        background = Self.color(palette?.background, fallback: 0x101421)
    }

    private static func color(_ hex: String?, fallback: UInt32) -> Color {
        let text = hex ?? ""
        let value = text.count == 7 && text.first == "#" ? UInt32(text.dropFirst(), radix: 16) ?? fallback : fallback
        return Color(red: Double((value >> 16) & 255) / 255,
                     green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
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
    @ObservedObject private var accessibility = InterfaceAccessibility.shared

    init(theme: InterfaceTheme, accent: Color? = nil, glitch: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.theme = theme; self.accent = accent; self.glitch = glitch; self.content = content()
    }

    @ViewBuilder var body: some View {
        if Redesign.enabled {
            content.padding(12).frame(maxWidth:340,alignment:.leading)
                .panelSurface(fill:DesignTokens.current.color("color.surface.raised"))
        } else { content.padding(12)
            .background(theme.background.opacity(accessibility.reduceTransparency ? 1 : 0.96),
                        in: CutCornerShape())
            .overlay(InterfaceBorder(color: accent ?? theme.primary, secondary: theme.secondary, glitch: glitch))
        }
    }
}

struct InterfaceButtonStyle: ButtonStyle {
    let color: Color
    var enabled = true
    @Environment(\.isEnabled) private var isEnabled

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if Redesign.enabled {
            let t=DesignTokens.current
            let colored=color == t.color("color.accent.teal") || color == t.color("color.accent.coral")
            TokenButtonStyle(danger:color == t.color("color.accent.coral"),neutral:!colored).makeBody(configuration:configuration)
                .environment(\.isEnabled,enabled && isEnabled)
        } else { configuration.label
            .font(InterfaceTypography.shared.body(13, weight: 500))
            .padding(.horizontal, 9).padding(.vertical, 6)
            .foregroundStyle(color)
            .background(color.opacity(configuration.isPressed ? 0.25 : 0.10), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.55), lineWidth: 1))
            .opacity(enabled && isEnabled ? 1 : 0.55)
        }
    }
}
