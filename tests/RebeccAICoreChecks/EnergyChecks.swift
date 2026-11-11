import RebeccAICore

func energyChecks() -> [(String, Bool)] {
    let enabled = EnergyPolicy.stressInterval(enabled: true, onBattery: true) == 15
        && EnergyPolicy.menuInterval(enabled: true, onBattery: true) == 3
        && EnergyPolicy.animationInterval(liveliness: 4, enabled: true, onBattery: true) == 0.25
    let plugged = EnergyPolicy.stressInterval(enabled: true, onBattery: false) == 5
        && EnergyPolicy.menuInterval(enabled: true, onBattery: false) == 0.2
        && EnergyPolicy.menuInterval(enabled: false, onBattery: false) == 0.2
        && EnergyPolicy.menuInterval(enabled: false, onBattery: true) == 1
        && EnergyPolicy.menuInterval(enabled: true, onBattery: nil) == 1
        && EnergyPolicy.animationInterval(liveliness: 4, enabled: false, onBattery: true) == 0.125
        && EnergyPolicy.animationInterval(liveliness: 0, enabled: true, onBattery: true) == nil
    let wake = EnergyPolicy.needsReset(elapsed: 90, interval: 15)
        && !EnergyPolicy.needsReset(elapsed: 15, interval: 15)
    return [("energy policy slows battery metrics and animation only when enabled", enabled && plugged),
            ("energy policy resets sampling after a long suspension", wake)]
}
