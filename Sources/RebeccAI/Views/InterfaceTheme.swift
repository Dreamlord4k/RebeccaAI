import RebeccAICore
import SwiftUI

struct InterfaceTheme {
    let primary: Color
    let secondary: Color
    let danger: Color
    let background: Color
    let telemetry = Color(red: 1, green: 0.47, blue: 0.40)
    let text = Color.white
    let secondaryText = Color.white.opacity(0.78)
    let fieldBackground = Color(red: 0.055, green: 0.07, blue: 0.11)
    let fieldBorder = Color.white.opacity(0.30)
    let fieldPlaceholder = Color.white.opacity(0.62)
    let errorText = Color(red: 1, green: 0.58, blue: 0.62)
    let warningText = Color(red: 1, green: 0.82, blue: 0.38)
    let disabledText = Color.white.opacity(0.46)
    var selection: Color { primary.opacity(0.38) }

    func stressAccent(_ level: Int?) -> Color {
        switch level {
        case 1: primary.opacity(0.82)
        case 2: Color(red: 1, green: 0.79, blue: 0.28)
        case 3: secondary
        case 4: danger
        default: primary
        }
    }

    init(palette: CharacterPalette?) {
        primary = Self.color(palette?.primary, fallback: 0x5fffd0)
        secondary = Self.color(palette?.secondary, fallback: 0xff4fcb)
        danger = Self.color(palette?.danger, fallback: 0xff243e)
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

    var body: some View {
        content.padding(12)
            .background(theme.background.opacity(accessibility.reduceTransparency ? 1 : 0.96),
                        in: CutCornerShape())
            .overlay(InterfaceBorder(color: accent ?? theme.primary, secondary: theme.secondary, glitch: glitch))
    }
}

struct InterfaceButtonStyle: ButtonStyle {
    let color: Color
    var enabled = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(InterfaceTypography.shared.body(13, weight: 500))
            .padding(.horizontal, 9).padding(.vertical, 6)
            .foregroundStyle(color)
            .background(color.opacity(configuration.isPressed ? 0.25 : 0.10), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.55), lineWidth: 1))
            .opacity(enabled && isEnabled ? 1 : 0.55)
    }
}
