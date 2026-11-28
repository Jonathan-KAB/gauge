import Foundation
import IOKit

struct GPUStats {
    var name: String?
    var utilization: Double?    // 0...1
}

final class GPUReader {
    func read() -> GPUStats {
        var stats = GPUStats()
        forEachIOService("IOAccelerator") { _, p in
            guard stats.utilization == nil,
                  let perf = p["PerformanceStatistics"] as? [String: Any],
                  let util = perf.double("Device Utilization %") ?? perf.double("GPU Activity(%)") else { return }
            stats.utilization = min(max(util / 100, 0), 1)
            stats.name = p["model"] as? String
        }
        return stats
    }
}
