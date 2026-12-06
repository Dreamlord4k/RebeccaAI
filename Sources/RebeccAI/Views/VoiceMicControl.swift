import RebeccAICore
import SwiftUI

struct MicHoldButton: View {
    @ObservedObject var controller: VoiceChatController
    let theme: InterfaceTheme

    var body: some View {
        micIcon
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .onKeyPress(.space) {
                Task { await toggle() }
                return .handled
            }
            .onKeyPress(.return) {
                Task { await toggle() }
                return .handled
            }
            .focusable()
            .disabled(isDisabled)
            .help(helpText)
            .accessibilityLabel("Диктовка")
            .accessibilityValue(controller.statusText)
            .accessibilityAction(named: Text("Начать диктовку")) {
                Task { await controller.start() }
            }
            .accessibilityAction(named: Text("Остановить диктовку")) {
                Task { await controller.stop() }
            }
            .accessibilityAction(named: Text("Зафиксировать диктовку")) {
                Task { await controller.lock() }
            }
            .accessibilityAction(named: Text("Отменить диктовку")) {
                Task { await controller.cancel() }
            }
    }

    @ViewBuilder private var micIcon: some View {
        Image(systemName: controller.isActive ? "mic.fill" : "mic")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(controller.isActive ? theme.danger : theme.primary)
                .frame(width: 22, height: 22)
                .background(DesignTokens.current.color("color.surface.raised"))
                .overlay(Rectangle().stroke(theme.primary.opacity(0.5), lineWidth: 1))
                .frame(width: 28, height: 28)
    }

    private var isDisabled: Bool {
        !controller.available
    }

    private var helpText: String {
        controller.available
            ? "Удерживайте для диктовки; потяните вверх, чтобы зафиксировать"
            : "Локальный ASR не найден"
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !controller.pressing {
                    controller.pressing = true
                    controller.didLock = false
                    controller.beginStart()
                    Task { await controller.start() }
                }
                if shouldLock(translation: value.translation.height) {
                    controller.didLock = true
                    Task { await controller.lock() }
                }
            }
            .onEnded { _ in
                controller.pressing = false
                if MicGesturePolicy.shouldStopOnRelease(
                    isRecording: controller.isRecording,
                    isLocked: controller.isLocked,
                    didLock: controller.didLock) {
                    Task { await controller.stop() }
                } else if controller.state == .requestingPermission ||
                            controller.state == .finalizing ||
                            controller.state == .idle {
                    controller.releaseWhileStarting()
                }
                controller.didLock = false
            }
    }

    private func shouldLock(translation: CGFloat) -> Bool {
        controller.isRecording &&
            !controller.didLock &&
            MicGesturePolicy.shouldLock(verticalTranslation: Double(translation))
    }

    private func toggle() async {
        if controller.isActive {
            await controller.stop()
        } else {
            await controller.start()
        }
    }
}
