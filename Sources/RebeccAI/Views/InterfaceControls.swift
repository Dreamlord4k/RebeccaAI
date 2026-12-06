import SwiftUI

/// Explicit field colors keep text, caret, selection and validation readable
/// regardless of the system light/dark appearance behind the panel.
struct InterfaceFieldModifier: ViewModifier {
    let theme: InterfaceTheme

    func body(content: Content) -> some View {
        content.foregroundStyle(theme.text).tint(theme.primary)
                .padding(.horizontal,12).padding(.vertical,6)
                .background(DesignTokens.current.color("color.surface.thread"))
                .overlay(Rectangle().stroke(DesignTokens.current.color("color.line.mid"),lineWidth:1))
    }
}

extension View {
    func interfaceField(_ theme: InterfaceTheme) -> some View {
        modifier(InterfaceFieldModifier(theme: theme))
    }
}
