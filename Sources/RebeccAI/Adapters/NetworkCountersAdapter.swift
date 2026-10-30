import Darwin
import Foundation
import RebeccAICore
import SystemConfiguration

struct NetworkCountersAdapter {
    func read(now: TimeInterval) -> NetworkCounters? {
        let ipv4 = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let ipv6 = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv6" as CFString) as? [String: Any]
        guard let name = (ipv4?["PrimaryInterface"] as? String) ?? (ipv6?["PrimaryInterface"] as? String),
              !name.isEmpty else { return nil }
        let index = if_nametoindex(name)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0, length <= 4_194_304 else { return nil }
        var data = Data(count: length)
        let result = data.withUnsafeMutableBytes { sysctl(&mib, u_int(mib.count), $0.baseAddress, &length, nil, 0) }
        guard result == 0, length <= data.count else { return nil }
        return data.withUnsafeBytes { buffer in
            var offset = 0
            while offset + 4 <= length {
                let headerLength = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                let type = buffer.load(fromByteOffset: offset + 3, as: UInt8.self)
                guard headerLength >= 4, offset + headerLength <= length else { return nil }
                if type == RTM_IFINFO2, headerLength >= MemoryLayout<if_msghdr2>.size {
                    let info = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if UInt32(info.ifm_index) == index && info.ifm_flags & IFF_UP != 0 {
                        return NetworkCounters(interface: name, received: info.ifm_data.ifi_ibytes,
                                               sent: info.ifm_data.ifi_obytes, time: now)
                    }
                }
                offset += headerLength
            }
            return nil
        }
    }
}
