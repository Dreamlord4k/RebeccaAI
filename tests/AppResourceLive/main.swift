import Foundation
import RebeccAICore

@main
struct AppResourceLiveChecks {
    @MainActor
    static func main() {
        guard let raw = ProcessInfo.processInfo.environment["REBECCAI_APP_PID"], let pid = Int32(raw) else {
            print("SKIP app resource live: REBECCAI_APP_PID is not set")
            return
        }
        let sampler = ProcessTreeSampler(rootPID: pid)
        var sample = sampler.sample()
        guard sample.processCount > 0 else {
            print("SKIP app resource live: PID \(pid) is not running")
            return
        }
        precondition(sample.cpuStatus == .measuring, "first app sample must be measuring")
        Thread.sleep(forTimeInterval: 1.0)
        sample = sampler.sample()
        precondition(sample.memoryStatus == .fresh && (sample.footprintBytes ?? 0) > 0)
        precondition(sample.cpuStatus == .fresh || sample.cpuStatus == .measuring)
        print("PASS live app resources: PID \(pid), processes \(sample.processCount), CPU \(sample.cpuPercent.map { String(format: "%.2f", $0) } ?? "measuring")%, footprint \(sample.footprintBytes ?? 0) bytes")
    }
}
