import RebeccAICore

func activityChecks() -> [(String, Bool)] {
    var settings = QuietSettings()
    settings.bundleIds = ["org.mozilla.firefox", "test.App"]
    let matched = ActiveApplication(bundleID: "org.mozilla.firefox").isQuiet(in: settings)
    let other = ActiveApplication(bundleID: "com.apple.finder").isQuiet(in: settings)
    let unknown = ActiveApplication(bundleID: nil).isQuiet(in: settings)
    let caseSensitive = ActiveApplication(bundleID: "test.app").isQuiet(in: settings)
    let app = ActiveApplication(bundleID: "com.apple.finder")
    let matchedPolicy = BehaviorPolicy.isQuiet(settings: settings, active: ActiveApplication(bundleID: "org.mozilla.firefox"), fullscreen: .windowed)
    let fullPolicy = BehaviorPolicy.isQuiet(settings: settings, active: app, fullscreen: .fullscreen)
    let unknownPolicy = BehaviorPolicy.isQuiet(settings: settings, active: app, fullscreen: .unknown)
    let windowedPolicy = BehaviorPolicy.isQuiet(settings: settings, active: app, fullscreen: .windowed)
    let appReason = BehaviorPolicy.quietReason(settings: settings, active: ActiveApplication(bundleID: "org.mozilla.firefox"), fullscreen: .windowed)
    let fullReason = BehaviorPolicy.quietReason(settings: settings, active: app, fullscreen: .fullscreen)
    let unknownReason = BehaviorPolicy.quietReason(settings: settings, active: app, fullscreen: .unknown)
    settings.enabled = false
    let disabledPolicy = BehaviorPolicy.isQuiet(settings: settings, active: app, fullscreen: .fullscreen)
    let disabled = ActiveApplication(bundleID: "org.mozilla.firefox").isQuiet(in: settings)
    return [
        ("active application quiet list respects enabled, exact bundle ID and unknown", matched && !other && !unknown && !caseSensitive && !disabled),
        ("quiet policy combines application and fullscreen", matchedPolicy && fullPolicy && !unknownPolicy && !windowedPolicy && !disabledPolicy),
        ("quiet reason names the active application or fullscreen", appReason == .application("org.mozilla.firefox") && fullReason == .fullscreen && unknownReason == nil),
        ("unknown fullscreen does not silence the mascot", !FullscreenState.unknown.requiresQuiet(enabled: true) && FullscreenState.fullscreen.requiresQuiet(enabled: true) && !FullscreenState.windowed.requiresQuiet(enabled: true) && !FullscreenState.unknown.requiresQuiet(enabled: false)),
    ]
}
