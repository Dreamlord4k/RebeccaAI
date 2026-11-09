import Foundation
import RebeccAICore

func resourceChecks() -> [(String, Bool)] {
    let first = ProcessIdentity(pid: 42, startSeconds: 100, startMicroseconds: 7)
    let worker = ProcessIdentity(pid: 43, startSeconds: 101, startMicroseconds: 8)
    let reading = ProcessReading(identity: first, cpuNanoseconds: 1_000_000_000, footprintBytes: 12_582_912)
    let firstSample = ProcessTreeMath.aggregate(previous: nil, previousWall: 100,
                                                current: [reading], now: 101, activeCPUs: 10)
    let measuring = firstSample.cpuStatus == .measuring && firstSample.cpuPercent == nil
        && firstSample.memoryStatus == .fresh && firstSample.footprintBytes == 12_582_912

    let busy = ProcessReading(identity: first, cpuNanoseconds: 1_750_000_000, footprintBytes: 12_582_912)
    let busySample = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                               current: [busy], now: 102, activeCPUs: 10)
    let cpuScale = busySample.cpuStatus == .fresh && busySample.cpuPercent.map { abs($0 - 3.75) < 0.000001 } == true

    let idle = ProcessReading(identity: first, cpuNanoseconds: 1_000_000_000, footprintBytes: 1)
    let idleSample = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                               current: [idle], now: 102, activeCPUs: 10)
    let idleIsZero = idleSample.cpuStatus == .fresh && idleSample.cpuPercent == 0

    let reused = ProcessIdentity(pid: 42, startSeconds: 200, startMicroseconds: 1)
    let reuseSample = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                                current: [ProcessReading(identity: reused, cpuNanoseconds: 2_000_000_000,
                                                                         footprintBytes: 1)],
                                                now: 102, activeCPUs: 10)
    let pidReuse = reuseSample.cpuStatus == .measuring && reuseSample.cpuPercent == nil

    let second = ProcessReading(identity: worker, cpuNanoseconds: 500_000_000, footprintBytes: 2)
    let disappeared = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000, worker: 400_000_000],
                                                previousWall: 100, current: [busy], now: 102, activeCPUs: 10)
    let disappearance = disappeared.cpuStatus == .measuring && disappeared.cpuPercent == nil

    let appeared = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                             current: [busy, second], now: 102, activeCPUs: 10)
    let newProcess = appeared.cpuStatus == .measuring && appeared.cpuPercent == nil

    let missingCPU = ProcessReading(identity: first, cpuNanoseconds: nil, footprintBytes: 12_582_912)
    let missingCPUSample = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                                     current: [missingCPU], now: 102, activeCPUs: 10)
    let missingCPUIsMeasuring = missingCPUSample.cpuStatus == .measuring
        && missingCPUSample.memoryStatus == .fresh && missingCPUSample.footprintBytes == 12_582_912

    let missingMemory = ProcessReading(identity: first, cpuNanoseconds: 2_000_000_000, footprintBytes: nil)
    let missingMemorySample = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                                        current: [missingMemory], now: 102, activeCPUs: 10)
    let missingMemoryIsUnavailable = missingMemorySample.memoryStatus == .unavailable
        && missingMemorySample.footprintBytes == nil

    let twoMemory = [reading, ProcessReading(identity: worker, cpuNanoseconds: 1, footprintBytes: 31_457_280)]
    let memorySum = ProcessTreeMath.footprint(twoMemory) == 44_040_192
    let memoryIncomplete = ProcessTreeMath.footprint([reading, missingMemory]) == nil

    let empty = ProcessTreeMath.aggregate(previous: nil, previousWall: nil, current: [],
                                          now: 102, activeCPUs: 10)
    let noProcesses = empty.cpuStatus == .unavailable && empty.memoryStatus == .unavailable
        && empty.processCount == 0 && empty.cpuPercent == nil

    let zeroInterval = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 102,
                                                 current: [busy], now: 102, activeCPUs: 10)
    let noInterval = zeroInterval.cpuStatus == .measuring

    let noCPUs = ProcessTreeMath.aggregate(previous: [first: 1_000_000_000], previousWall: 100,
                                           current: [busy], now: 102, activeCPUs: 0)
    let noActiveCPUs = noCPUs.cpuStatus == .measuring

    let snapshot = ResourceSnapshot.unavailable(.gpu, unit: .percent, timestamp: 10,
                                                source: "test", attribution: .system,
                                                detail: "no process attribution")
    let unavailable = snapshot.value == nil && snapshot.status == .unavailable
        && snapshot.attribution == .system && snapshot.detail == "no process attribution"

    return [
        ("first process sample is measuring, not zero", measuring),
        ("app CPU uses all active CPUs and project scale", cpuScale),
        ("idle process delta is a measured zero", idleIsZero),
        ("PID reuse resets the process baseline", pidReuse),
        ("disappeared process resets the process baseline", disappearance),
        ("new process resets the process baseline", newProcess),
        ("missing process CPU is measuring while memory stays available", missingCPUIsMeasuring),
        ("missing process footprint is unavailable, not zero", missingMemoryIsUnavailable),
        ("process footprint sums only complete readings", memorySum && memoryIncomplete),
        ("empty process tree is unavailable", noProcesses),
        ("invalid interval or CPU count is measuring", noInterval && noActiveCPUs),
        ("unavailable resource keeps nil value and reason", unavailable),
    ]
}
