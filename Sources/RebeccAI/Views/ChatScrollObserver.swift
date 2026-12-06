import AppKit
import SwiftUI

/// Observes the real NSScrollView used by SwiftUI. Preference-based bottom
/// detection is unreliable with a LazyVStack because off-screen markers may
/// never be laid out; the scroll view's bounds notification is authoritative.
struct ChatScrollObserver: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { context.coordinator.attach(to: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onChange = onChange
        if context.coordinator.scrollView == nil {
            DispatchQueue.main.async { context.coordinator.attach(to: nsView) }
        }
    }

    @MainActor final class Coordinator {
        var onChange: (Bool) -> Void
        weak var scrollView: NSScrollView?
        private var observer: NSObjectProtocol?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
        }

        func attach(to view: NSView) {
            guard scrollView == nil, let scroll = view.enclosingScrollView else { return }
            scrollView = scroll
            scroll.contentView.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scroll.contentView,
                queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.report() } }
            report()
        }

        func report() {
            guard let scrollView, let document = scrollView.documentView else { return }
            let distance = document.bounds.maxY - scrollView.contentView.bounds.maxY
            onChange(distance <= 28)
        }

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
