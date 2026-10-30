import Foundation
import RebeccAICore

func phraseChecks() -> [(String, Bool)] {
    let book: PhraseBook = ["greeting": ["neutral": ["Привет, {name}!"]]]
    let chosen = PhraseSelector.choose(book: book, event: "greeting", emotion: "neutral", userName: "Арсений") == "Привет, Арсений!"
    let missing = PhraseSelector.choose(book: book, event: "missing", emotion: "neutral") == nil
    var policy = InitiativePolicy()
    func event(_ cpu: Double?, _ battery: Double?, _ onBattery: Bool?, _ disk: Double?, _ quiet: Bool, _ level: Int, _ now: Double) -> String? {
        policy.event(cpu: cpu, battery: battery, onBattery: onBattery, diskUsed: disk, quiet: quiet, liveliness: level, now: now)
    }
    let below = event(94.9, 21, true, 94.9, false, 4, 1) == nil
    let quiet = event(99, nil, nil, nil, true, 4, 2) == nil
    let disabled = event(99, nil, nil, nil, false, 0, 3) == nil
    let high = event(95, nil, nil, nil, false, 4, 4) == "cpu_high"
    let repeated = event(100, nil, nil, nil, false, 4, 5) == nil
    let cooled = event(nil, 20, true, nil, false, 4, 454) == "battery_low"
    let plugged = event(nil, 10, false, 95, false, 4, 904) == "disk_full"
    return [("phrase templates use the configured form of address", chosen && missing),
            ("initiative respects thresholds, quiet, power and cooldown", below && quiet && disabled && high && repeated && cooled && plugged)]
}
