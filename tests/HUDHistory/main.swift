import Foundation
var history = HUDHistory()
for i in 0...70 { history.append(HUDSample(time: Double(i), cpu: i == 65 ? nil : 0.2, memory: 0.5, disk: 0.7, gpu: i == 65 ? nil : 0.3)) }
precondition(history.samples.count == 61 && history.samples.first?.time == 10)
precondition(history.samples.first(where: { $0.time == 65 })?.cpu == nil, "missing data must remain missing")
precondition(history.samples.first(where: { $0.time == 65 })?.gpu == nil, "missing GPU data must remain missing")
precondition(history.samples.first(where: { $0.time == 10 })?.gpu == 0.3, "GPU history must be retained")
history.append(HUDSample(time: .nan, cpu: nil, memory: nil, disk: nil))
precondition(history.samples.count == 61, "invalid time must be ignored")
history.append(HUDSample(time: 1, cpu: nil, memory: nil, disk: nil))
precondition(history.samples.count == 1 && history.samples[0].time == 1, "clock reset must clear history")
history.reset()
precondition(history.samples.isEmpty)
print("PASS: 60-second HUD history, CPU/GPU gaps, clock reset")
