import AppKit
import RebeccAICore

@MainActor
final class ActivityMonitor {
    private var observer: NSObjectProtocol?
    var onChange: (() -> Void)?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
    }

    var current: ActiveApplication {
        ActiveApplication(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        onChange = nil
    }
}
