public enum BehaviorPolicy {
    public static func isQuiet(settings: QuietSettings, active: ActiveApplication, fullscreen: FullscreenState) -> Bool {
        guard settings.enabled else { return false }
        return active.isQuiet(in: settings) || fullscreen.requiresQuiet(enabled: settings.fullscreen)
    }
}
