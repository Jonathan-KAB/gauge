import Darwin
import Foundation

struct CPUStats {
    var total: Double = 0      // 0...1
    var user: Double = 0
    var system: Double = 0
    var perCore: [Double] = []
    var load: (Double, Double, Double) = (0, 0, 0)
    var coreCount: Int = ProcessInfo.processInfo.activeProcessorCount
}

/// Reads per-core CPU ticks via `host_processor_info` and turns deltas into utilisation.
final class CPUReader {
    private struct Ticks { var user, system, idle, nice: UInt64 }
    private var previous: [Ticks] = []

    func read() -> CPUStats {
        var stats = CPUStats()

        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                  &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return stats }
        defer {
            vm_deallocate(mach_task_self_,
                          vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var current: [Ticks] = []
        current.reserveCapacity(Int(cpuCount))
        for i in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * i
            func t(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(state)])) }
            current.append(Ticks(user: t(CPU_STATE_USER), system: t(CPU_STATE_SYSTEM),
                                 idle: t(CPU_STATE_IDLE), nice: t(CPU_STATE_NICE)))
        }

        if previous.count == current.count {
            var sumUser = 0.0, sumSys = 0.0, sumAll = 0.0
            for (p, c) in zip(previous, current) {
                // UInt32 counters can wrap; use wrapping subtraction on the 32-bit domain.
                let du = Double(UInt32(truncatingIfNeeded: c.user &- p.user))
                let ds = Double(UInt32(truncatingIfNeeded: c.system &- p.system))
                let di = Double(UInt32(truncatingIfNeeded: c.idle &- p.idle))
                let dn = Double(UInt32(truncatingIfNeeded: c.nice &- p.nice))
                let all = du + ds + di + dn
                stats.perCore.append(all > 0 ? (du + ds + dn) / all : 0)
                sumUser += du + dn; sumSys += ds; sumAll += all
            }
            if sumAll > 0 {
                stats.user = sumUser / sumAll
                stats.system = sumSys / sumAll
                stats.total = stats.user + stats.system
            }
        } else {
            stats.perCore = Array(repeating: 0, count: current.count)
        }
        previous = current
        stats.coreCount = current.count

        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { stats.load = (loads[0], loads[1], loads[2]) }
        return stats
    }
}
