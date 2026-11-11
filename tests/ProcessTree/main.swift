import Foundation
import RebeccAICore

@main
struct ProcessTreeChecks {
    static func main() {
        let sampler = ProcessTreeSampler()
        var last = sampler.sample()
        precondition(last.processCount >= 1, "the app process tree must contain at least the app process")
        precondition(last.cpuStatus == .measuring, "the first app CPU sample must be measuring")
        precondition(last.memoryStatus == .fresh && (last.footprintBytes ?? 0) > 0,
                     "the app footprint must be available on the first sample")
        for _ in 0..<5 {
            Thread.sleep(forTimeInterval: 0.4)
            last = sampler.sample()
            if last.cpuStatus == .fresh { break }
        }
        if let cpu = last.cpuPercent {
            precondition(cpu.isFinite && (0...100).contains(cpu))
            print("PASS: app process tree: \(last.processCount) process(es), CPU \(String(format: "%.2f", cpu))%, footprint \(last.footprintBytes ?? 0) bytes")
        } else {
            precondition(last.cpuStatus == .measuring, "a non-fresh app CPU sample must be measuring, not unavailable")
            print("PASS: app process tree: \(last.processCount) process(es), CPU measuring")
        }
        precondition((last.footprintBytes ?? 0) > 0, "app footprint must remain available")
    }
}
