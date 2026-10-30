import Foundation

public enum PhraseSelector {
    public static func choose(book: PhraseBook, event: String, emotion: String, userName: String? = nil) -> String? {
        guard let templates = book[event]?[emotion], let phrase = templates.randomElement() else { return nil }
        return phrase.replacingOccurrences(of: "{name}", with: userName ?? "эй")
    }
}

public struct InitiativePolicy: Sendable {
    private var lastShown: TimeInterval?
    public init() {}

    public mutating func event(cpu: Double?, battery: Double?, onBattery: Bool?, diskUsed: Double?,
                               quiet: Bool, liveliness: Int, now: TimeInterval) -> String? {
        guard !quiet, (1...4).contains(liveliness), now.isFinite else { return nil }
        let cooldown = Double(1800 / liveliness)
        guard lastShown.map({ now >= $0 && now - $0 >= cooldown }) ?? true else { return nil }
        let event: String?
        if onBattery == true, let battery, battery.isFinite, (0...20).contains(battery) { event = "battery_low" }
        else if let cpu, cpu.isFinite, (95...100).contains(cpu) { event = "cpu_high" }
        else if let diskUsed, diskUsed.isFinite, (95...100).contains(diskUsed) { event = "disk_full" }
        else { event = nil }
        if event != nil { lastShown = now }
        return event
    }
}
