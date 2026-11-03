import Foundation

let provider = IORegistryGPUProvider()
let sample = provider.sample()
if let value = sample.value {
    precondition(value.isFinite && (0...100).contains(value))
    print("PASS: IORegistry GPU provider returned \(String(format: "%.0f", value))% (\(sample.source))")
} else {
    precondition(sample.unavailableReason?.isEmpty == false)
    print("PASS: IORegistry GPU provider honestly unavailable: \(sample.unavailableReason ?? "")")
}
precondition(IORegistryGPUProvider.sample(from: nil).value == nil)
precondition(IORegistryGPUProvider.sample(from: ["PerformanceStatistics": ["Device Utilization %": NSNumber(value: 42.0)]]).value == 42)
precondition(IORegistryGPUProvider.sample(from: ["PerformanceStatistics": [:]]).value == nil)
precondition(IORegistryGPUProvider.sample(from: ["PerformanceStatistics": ["Device Utilization %": NSNumber(value: 101.0)]]).value == nil)
precondition(IORegistryGPUProvider.sample(from: ["PerformanceStatistics": ["Device Utilization %": NSNumber(value: Double.nan)]]).value == nil)
print("PASS: GPU provider rejects missing, malformed and out-of-range samples")
