import Foundation

public enum PhraseSelector {
    public static func choose(book: PhraseBook, event: String, emotion: String, userName: String? = nil) -> String? {
        guard let templates = book[event]?[emotion], let phrase = templates.randomElement() else { return nil }
        return phrase.replacingOccurrences(of: "{name}", with: userName ?? "эй")
    }

    /// Character-specific framing lives in phrases.json under `fact`; the
    /// verified fact text itself comes from the neutral catalog.
    public static func chooseFact(book: PhraseBook, fact: AmbientFact, userName: String? = nil) -> String {
        let template = book["fact"]?["neutral"]?.randomElement()
            ?? book["fact"]?["pleased"]?.randomElement()
            ?? "{fact}"
        return template
            .replacingOccurrences(of: "{fact}", with: fact.text)
            .replacingOccurrences(of: "{name}", with: userName ?? "эй")
    }
}

public struct InitiativePolicy: Sendable {
    private var lastShown: TimeInterval?
    private var idleBaseline: TimeInterval?
    private var lastWasIdle = false
    public init() {}

    public mutating func event(cpu: Double?, battery: Double?, onBattery: Bool?, diskUsed: Double?,
                               quiet: Bool, liveliness: Int, now: TimeInterval) -> String? {
        guard !quiet, (1...4).contains(liveliness), now.isFinite else { return nil }
        if idleBaseline == nil { idleBaseline = now }
        let cooldown = Double(1800 / liveliness)
        let warning: String?
        if onBattery == true, let battery, battery.isFinite, (0...20).contains(battery) { warning = "battery_low" }
        else if let cpu, cpu.isFinite, (95...100).contains(cpu) { warning = "cpu_high" }
        else if let diskUsed, diskUsed.isFinite, (95...100).contains(diskUsed) { warning = "disk_full" }
        else { warning = nil }
        if let warning {
            // A warning outranks a just-shown idle phrase; otherwise apply the
            // shared cooldown so one event cannot flood the bubble.
            if let lastShown, now >= lastShown, now - lastShown < cooldown, !lastWasIdle { return nil }
            if let lastShown, now < lastShown { return nil }
            lastShown = now
            lastWasIdle = false
            return warning
        }
        let sinceBaseline = idleBaseline.map { now - $0 } ?? 0
        let last = lastShown.map { now >= $0 ? now - $0 : -1 } ?? sinceBaseline
        guard last >= 0, last >= cooldown else { return nil }
        lastShown = now
        lastWasIdle = true
        return "idle"
    }
}
