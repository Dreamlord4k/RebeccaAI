public enum FullscreenState: Equatable, Sendable {
    case fullscreen, windowed, unknown

    public func requiresQuiet(enabled: Bool) -> Bool {
        enabled && self != .windowed
    }
}
