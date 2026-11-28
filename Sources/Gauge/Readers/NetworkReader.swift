import Darwin
import Foundation
import SystemConfiguration

struct NetworkStats {
    var downPerSec: Double = 0
    var upPerSec: Double = 0
    var totalDown: UInt64 = 0      // since boot, physical interfaces
    var totalUp: UInt64 = 0
    var primaryInterface: String?
    var localIP: String?
}

final class NetworkReader {
    private var lastIn: UInt64 = 0
    private var lastOut: UInt64 = 0
    private var lastTime: Date?

    /// Interfaces that represent real traffic (skip loopback, tunnels, AWDL, bridges…).
    private func isPhysical(_ name: String) -> Bool {
        name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    func read() -> NetworkStats {
        var stats = NetworkStats()
        let (inBytes, outBytes) = counters()
        stats.totalDown = inBytes
        stats.totalUp = outBytes

        let now = Date()
        if let lastTime {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0 {
                stats.downPerSec = inBytes >= lastIn ? Double(inBytes - lastIn) / dt : 0
                stats.upPerSec = outBytes >= lastOut ? Double(outBytes - lastOut) / dt : 0
            }
        }
        lastIn = inBytes; lastOut = outBytes; lastTime = now

        stats.primaryInterface = primaryInterface()
        if let iface = stats.primaryInterface { stats.localIP = ipv4(for: iface) }
        return stats
    }

    /// 64-bit interface counters via sysctl NET_RT_IFLIST2 (getifaddrs only exposes 32-bit ones).
    private func counters() -> (UInt64, UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buffer, &len, nil, 0) == 0 else { return (0, 0) }

        var totalIn: UInt64 = 0, totalOut: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard hdr.ifm_msglen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= len {
                    let h2 = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if if_indextoname(UInt32(h2.ifm_index), &nameBuf) != nil,
                       isPhysical(String(cString: nameBuf)) {
                        totalIn += h2.ifm_data.ifi_ibytes
                        totalOut += h2.ifm_data.ifi_obytes
                    }
                }
                offset += Int(hdr.ifm_msglen)
            }
        }
        return (totalIn, totalOut)
    }

    private func primaryInterface() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "Gauge" as CFString, nil, nil),
              let dict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        else { return nil }
        return dict["PrimaryInterface"] as? String
    }

    private func ipv4(for interface: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: ifa.ifa_name) == interface else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }
}
