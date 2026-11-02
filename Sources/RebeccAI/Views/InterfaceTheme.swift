import RebeccAICore
import SwiftUI

struct InterfaceTheme {
    let primary: Color
    let secondary: Color
    let danger: Color
    let background: Color
    let telemetry = Color(red: 1, green: 0.47, blue: 0.40)

    func stressAccent(_ level: Int?) -> Color {
        switch level {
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
    var accent: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content.padding(12)
            .background(theme.background.opacity(0.96), in: CutCornerShape())
            .overlay(CutCornerShape().stroke((accent ?? theme.primary).opacity(0.7), lineWidth: 1))
    }
}
