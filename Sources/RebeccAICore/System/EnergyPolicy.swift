import Foundation

public enum EnergyPolicy {
    public static func conserving(enabled: Bool, onBattery: Bool?) -> Bool { enabled && onBattery == true }
    public static func stressInterval(enabled: Bool, onBattery: Bool?) -> TimeInterval {
        conserving(enabled: enabled, onBattery: onBattery) ? 15 : 5
    }
    public static func menuInterval(enabled: Bool, onBattery: Bool?) -> TimeInterval {
        // Visible HUD on AC is the high-resolution graph mode. Battery keeps the
        // previous 1/3 s policy; unknown power state stays at the conservative 1 s.
        if onBattery == false { return 0.2 }
        return conserving(enabled: enabled, onBattery: onBattery) ? 3 : 1
    }
    public static func animationInterval(liveliness: Int, enabled: Bool, onBattery: Bool?) -> TimeInterval? {
        guard (1...4).contains(liveliness) else { return nil }
        return (conserving(enabled: enabled, onBattery: onBattery) ? 2.0 : 1.0) / Double(liveliness * 2)
    }
    public static func needsReset(elapsed: TimeInterval, interval: TimeInterval) -> Bool {
        elapsed.isFinite && interval.isFinite && interval > 0 && elapsed > max(60, interval * 2)
    }
}
