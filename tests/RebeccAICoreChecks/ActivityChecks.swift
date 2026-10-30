import RebeccAICore

func activityChecks() -> [(String, Bool)] {
    var settings = QuietSettings()
    settings.bundleIds = ["org.mozilla.firefox", "test.App"]
    let matched = ActiveApplication(bundleID: "org.mozilla.firefox").isQuiet(in: settings)
    let other = ActiveApplication(bundleID: "com.apple.finder").isQuiet(in: settings)
    let unknown = ActiveApplication(bundleID: nil).isQuiet(in: settings)
    let caseSensitive = ActiveApplication(bundleID: "test.app").isQuiet(in: settings)
    settings.enabled = false
    let disabled = ActiveApplication(bundleID: "org.mozilla.firefox").isQuiet(in: settings)
    return [("active application quiet list respects enabled, exact bundle ID and unknown", matched && !other && !unknown && !caseSensitive && !disabled)]
}
