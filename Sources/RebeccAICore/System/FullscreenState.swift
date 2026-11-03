public enum FullscreenState: Equatable, Sendable {
    case fullscreen, windowed, unknown

    public func requiresQuiet(enabled: Bool) -> Bool {
        // Unknown means the AX check is unavailable; it must not silence the mascot.
        enabled && self == .fullscreen
    }
}
