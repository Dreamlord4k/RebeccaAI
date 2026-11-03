import AppKit
import SwiftUI

@MainActor
final class InterfaceAccessibility: ObservableObject {
    static let shared = InterfaceAccessibility()
    @Published private(set) var reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    @Published private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var observer: NSObjectProtocol?

    private init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
                self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
    }
}

struct InterfaceScanlines: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for y in stride(from: CGFloat(0), through: size.height, by: 4) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.025)), lineWidth: 1)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct InterfaceBorder: View {
    let color: Color
    let secondary: Color
    let glitch: CGFloat

    var body: some View {
        ZStack {
            CutCornerShape().stroke(color.opacity(0.7), lineWidth: 1)
            if glitch != 0 {
                CutCornerShape().stroke(secondary.opacity(0.45), lineWidth: 1).offset(x: glitch)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
