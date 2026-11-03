import Foundation
import IOKit

struct GPUSample: Equatable, Sendable {
    let value: Double?
    let source: String
    let unavailableReason: String?
    let timestamp: Date

    static func unknown(_ reason: String) -> GPUSample {
        GPUSample(value: nil, source: "IORegistry", unavailableReason: reason, timestamp: Date())
    }
}

protocol GPUProviding: Sendable {
    func sample() -> GPUSample
}

/// Read-only overall GPU utilization from the AGX accelerator's public
/// PerformanceStatistics. This is the device-wide value, not a per-process or
/// per-model GPU percentage. No sudo, kext or private API call is required.
struct IORegistryGPUProvider: GPUProviding {
    func sample() -> GPUSample {
        guard let matching = IOServiceMatching("AGXAccelerator") else {
            return .unknown("AGXAccelerator не найден")
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return .unknown("AGXAccelerator не найден") }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any] else {
            return .unknown("Свойства AGXAccelerator недоступны")
        }
        return Self.sample(from: dictionary)
    }

    static func sample(from dictionary: [String: Any]?) -> GPUSample {
        guard let statistics = dictionary?["PerformanceStatistics"] as? [String: Any],
              let value = statistics["Device Utilization %"] as? NSNumber else {
            return .unknown("Device Utilization % недоступен")
        }
        guard value.doubleValue.isFinite, (0...100).contains(value.doubleValue) else {
            return .unknown("Device Utilization % вне диапазона")
        }
        return GPUSample(value: value.doubleValue, source: "AGXAccelerator/Device Utilization %",
                         unavailableReason: nil, timestamp: Date())
    }
}
