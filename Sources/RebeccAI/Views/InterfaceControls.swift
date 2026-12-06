import SwiftUI

/// Explicit field colors keep text, caret, selection and validation readable
/// regardless of the system light/dark appearance behind the panel.
struct InterfaceFieldModifier: ViewModifier {
    let theme: InterfaceTheme

    func body(content: Content) -> some View {
        if Redesign.enabled {
            content.foregroundStyle(theme.text).tint(theme.primary)
                .padding(.horizontal,12).padding(.vertical,6)
                .background(DesignTokens.current.color("color.surface.thread"))
                .overlay(Rectangle().stroke(DesignTokens.current.color("color.line.mid"),lineWidth:1))
        } else { content
            .font(InterfaceTypography.shared.body(14))
            .foregroundStyle(theme.text)
            .tint(theme.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(theme.fieldBackground, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.fieldBorder, lineWidth: 1))
        }
    }
}

extension View {
    func interfaceField(_ theme: InterfaceTheme) -> some View {
        modifier(InterfaceFieldModifier(theme: theme))
    }
}
