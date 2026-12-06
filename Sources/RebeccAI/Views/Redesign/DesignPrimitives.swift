import SwiftUI

struct BubbleShape: Shape {
    var mine = false
    var cut: CGFloat = 12
    func path(in rect: CGRect) -> Path {
        let c = min(cut, rect.width / 2, rect.height / 2)
        var p = Path()
        if mine {
            p.move(to: CGPoint(x: 0, y: 0)); for point in [
                CGPoint(x: rect.maxX - c, y: 0), CGPoint(x: rect.maxX, y: c),
                CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: c, y: rect.maxY),
                CGPoint(x: 0, y: rect.maxY - c)] { p.addLine(to: point) }
        } else {
            p.move(to: CGPoint(x: c, y: 0)); for point in [
                CGPoint(x: rect.maxX, y: 0), CGPoint(x: rect.maxX, y: rect.maxY - c),
                CGPoint(x: rect.maxX - c, y: rect.maxY), CGPoint(x: 0, y: rect.maxY), CGPoint(x: 0, y: c)] { p.addLine(to: point) }
        }
        p.closeSubpath(); return p
    }
}

struct PanelSurface: ViewModifier {
    var fill: Color = DesignTokens.current.color("color.surface.case")
    var border: Color = DesignTokens.current.color("color.line.edge")
    func body(content: Content) -> some View {
        content.background(fill, in: BubbleShape(cut: 16))
            .clipShape(BubbleShape(cut: 16))
            .overlay(BubbleShape(cut: 16).strokeBorderCompatible(border))
            .preferredColorScheme(.dark)
    }
}

private extension Shape {
    func strokeBorderCompatible(_ color: Color) -> some View {
        stroke(color, lineWidth: 1).allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension View {
    @MainActor func panelSurface(fill: Color? = nil, border: Color? = nil) -> some View {
        modifier(PanelSurface(fill: fill ?? DesignTokens.current.color("color.surface.case"),
                              border: border ?? DesignTokens.current.color("color.line.edge")))
    }
}

struct Hairline: View {
    var color = DesignTokens.current.color("color.line.hair")
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(color).frame(height: 1 / max(1, scale))
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct TokenButtonStyle: ButtonStyle {
    var primary = false
    var danger = false
    var neutral = false
    func makeBody(configuration: Configuration) -> some View {
        TokenButtonLabel(label: configuration.label, pressed: configuration.isPressed, primary: primary, danger: danger, neutral: neutral)
    }
}

enum TokenButtonVisualState: String, CaseIterable {
    case normal, hover, focus, pressed, disabled
}

private final class TokenHoverState: ObservableObject { @Published var value = false }

private struct TokenButtonLabel<Label: View>: View {
    let label: Label
    let pressed: Bool
    let primary: Bool
    let danger: Bool
    let neutral: Bool
    @StateObject private var hover = TokenHoverState()
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    private var state: TokenButtonVisualState {
        !enabled ? .disabled : pressed ? .pressed : focused ? .focus : hover.value ? .hover : .normal
    }
    var body: some View {
        TokenButtonFace(state: state, primary: primary, danger: danger, neutral: neutral) { label }
            .onHover { hover.value = $0 }
    }
}

struct TokenButtonFace<Label: View>: View {
    let state: TokenButtonVisualState
    var primary = false
    var danger = false
    var neutral = false
    @ViewBuilder let label: Label
    private var accent: Color { DesignTokens.current.color(neutral ? "color.text.secondary" : danger ? "color.accent.coral" : "color.accent.teal") }
    var body: some View {
        label.font(InterfaceTypography.shared.mono(10, weight: 500))
            .padding(.horizontal, 10).frame(minHeight: 28)
            .foregroundStyle(primary ? DesignTokens.current.color("color.accent.on-accent") : accent)
            .background(primary ? accent : accent.opacity(state == .pressed ? 0.22 : state == .hover ? 0.12 : 0.02), in: BubbleShape(cut: 4))
            .overlay(BubbleShape(cut: 4).stroke(state == .focus ? Color.white : accent.opacity(state == .disabled ? 0.25 : 0.8), lineWidth: state == .focus ? 2 : 1))
            .opacity(state == .disabled ? 0.45 : 1)
    }
}

struct ComposerShell<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(.horizontal, 10).padding(.vertical, 8)
            .background(DesignTokens.current.color("composer.well.fill"))
            .overlay(Rectangle().stroke(DesignTokens.current.color("composer.well.border"), lineWidth: 1))
    }
}

struct TokenFocusOutline:ViewModifier {
    @Environment(\.isFocused) private var focused
    func body(content:Content)->some View {
        content.overlay(Rectangle().stroke(focused ? DesignTokens.current.color("color.text.primary") : .clear,lineWidth:2)
            .allowsHitTesting(false).accessibilityHidden(true))
    }
}
