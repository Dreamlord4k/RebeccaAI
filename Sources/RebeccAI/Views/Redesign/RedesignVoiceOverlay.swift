import SwiftUI

struct RedesignVoiceOverlay: View {
    @ObservedObject var controller: VoiceChatController
    var body: some View {
        VoiceOverlayContent(title: controller.isCapturing ? "ЗАПИСЬ" : controller.isActive ? "РАСШИФРОВКА" : controller.statusText,
                            elapsed: controller.isCapturing ? controller.elapsedText : nil,
                            level: controller.isCapturing ? Double(controller.level) : nil,
                            locked: controller.isLocked,
                            stop: controller.isLocked || (controller.isCapturing && !controller.pressing) ? { Task { await controller.stop() } } : nil,
                            cancel: { Task { await controller.cancel() } })
            .accessibilityLabel(controller.statusText)
    }
}

struct VoiceOverlayContent: View {
    let title: String
    var elapsed: String?
    var level: Double?
    var locked = false
    var stop: (() -> Void)?
    let cancel: () -> Void
    private var t: DesignTokens { .current }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if level != nil { Rectangle().fill(t.color("color.accent.coral")).frame(width: 6, height: 6).accessibilityHidden(true) }
                else { PixelMark(state: .busy, size: 14) }
                Text(title).font(InterfaceTypography.shared.mono(10, weight: 500))
                    .foregroundStyle(t.color(level == nil ? "color.accent.teal" : "color.accent.coral"))
                    .fixedSize(horizontal: false, vertical: true)
                if locked { Image(systemName: "lock.fill").accessibilityLabel("Запись зафиксирована") }
                if let elapsed { Text(elapsed).font(InterfaceTypography.shared.mono(10)) }
                Spacer(minLength: 0)
                if let stop { Button("Стоп", action: stop).buttonStyle(.plain).accessibilityLabel("Остановить диктовку") }
                Button("Отмена", action: cancel).buttonStyle(.plain).accessibilityLabel("Отменить диктовку")
            }.font(InterfaceTypography.shared.mono(10))
            if let level {
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<28, id: \.self) { index in
                        Rectangle().fill(t.color("color.accent.coral").opacity(0.7))
                            .frame(width: 2, height: max(2, min(18, CGFloat(level) * 18 * (index.isMultiple(of: 3) ? 1 : 0.6))))
                    }
                }.frame(height: 18).accessibilityHidden(true)
            }
        }.padding(12)
            .frame(maxWidth: 392, alignment: .leading)
            .foregroundStyle(t.color("color.text.secondary"))
            .background(t.color("voice.overlay.fill"), in: BubbleShape(cut: 10))
            .overlay(BubbleShape(cut: 10).stroke(t.color("voice.overlay.stroke"), lineWidth: 1))
    }
}
