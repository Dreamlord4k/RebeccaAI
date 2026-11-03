public enum QuietReason: Equatable, Sendable {
    case application(String)
    case fullscreen

    public var description: String {
        switch self {
        case .application(let bundleID): "приложение \(bundleID)"
        case .fullscreen: "полноэкранное приложение"
        }
    }
}

public enum BehaviorPolicy {
    public static func quietReason(settings: QuietSettings, active: ActiveApplication,
                                   fullscreen: FullscreenState) -> QuietReason? {
        guard settings.enabled else { return nil }
        if active.isQuiet(in: settings), let bundleID = active.bundleID {
            return .application(bundleID)
        }
        if settings.fullscreen && fullscreen == .fullscreen { return .fullscreen }
        return nil
    }

    public static func isQuiet(settings: QuietSettings, active: ActiveApplication, fullscreen: FullscreenState) -> Bool {
        quietReason(settings: settings, active: active, fullscreen: fullscreen) != nil
    }
}
