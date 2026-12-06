import SwiftUI

struct WindowHeading: View {
    let title: String
    var height: CGFloat = 34
    var markRoot: URL?
    var close: (() -> Void)?
    var drag: ((ChatDragPhase, CGPoint) -> Void)?
    var body: some View {
        HStack(spacing: 8) {
            PixelMark(directory: markRoot, size: 14)
            Text(title.uppercased()).font(InterfaceTypography.shared.mono(10.5, weight: 500))
                .tracking(2.6).lineLimit(1)
            Spacer(minLength: 0)
            if let close {
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 10)).frame(width:28,height:28).modifier(TokenFocusOutline()) }
                    .buttonStyle(.plain).accessibilityLabel("Закрыть \(title)")
            }
        }.foregroundStyle(DesignTokens.current.color("color.text.primary"))
            .padding(.horizontal, 10).frame(height: height)
            .background(DesignTokens.current.color("color.surface.statusStrip"))
            .background { if let drag { ChatDragHandle(drag: drag) } }
            .overlay(alignment: .bottom) { Hairline() }
    }
}
