import Foundation
import IOKit
import IOKit.ps

struct BatteryStats {
    var present = false
    var charge: Double = 0              // 0...1
    var isCharging = false
    var onAC = false
    var minutesRemaining: Int?          // to empty or to full, depending on state
    var cycleCount: Int?
    var health: Double?                 // max capacity / design capacity
    var temperatureC: Double?
    var watts: Double?                  // instantaneous; negative = discharging
    var adapterWatts: Int?
    var condition: String?
}

final class BatteryReader {
    func read() -> BatteryStats {
        var stats = BatteryStats()

        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                      (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
                stats.present = true
                let cur = d.double(kIOPSCurrentCapacityKey) ?? 0
                let max = d.double(kIOPSMaxCapacityKey) ?? 100
                stats.charge = max > 0 ? cur / max : 0
                stats.isCharging = (d[kIOPSIsChargingKey] as? Bool) ?? false
                stats.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                let key = stats.isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
                if let mins = d.int(key), mins > 0 { stats.minutesRemaining = mins }
                stats.condition = d[kIOPSBatteryHealthKey] as? String
            }
        }
        guard stats.present else { return stats }

        forEachIOService("AppleSmartBattery") { _, p in
            // Newer macOS releases moved several keys into a nested "BatteryData" dictionary.
            let nested = p["BatteryData"] as? [String: Any] ?? [:]
            func num(_ key: String) -> Double? { p.double(key) ?? nested.double(key) }

            stats.cycleCount = p.int("CycleCount") ?? nested.int("CycleCount")
            let design = num("DesignCapacity")
            let maxCap = num("AppleRawMaxCapacity") ?? num("NominalChargeCapacity")
            if let design, let maxCap, design > 0 { stats.health = min(maxCap / design, 1.0) }
            if let t = num("Temperature") ?? num("VirtualTemperature"), t > 0 { stats.temperatureC = t / 100 }
            if let mv = p.double("Voltage"), let ma = p.int("InstantAmperage") ?? p.int("Amperage") {
                // Amperage is reported as a signed 64-bit value stored unsigned on some models.
                let signed = Double(Int64(truncatingIfNeeded: ma))
                stats.watts = mv / 1000 * signed / 1000
            }
            if let adapter = p["AdapterDetails"] as? [String: Any] {
                stats.adapterWatts = adapter.int("Watts")
            }
        }
        return stats
    }
}
