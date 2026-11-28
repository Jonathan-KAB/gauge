import Foundation

struct Fan: Identifiable {
    let id: Int
    var rpm: Double
    var minRPM: Double
    var maxRPM: Double
    var fraction: Double { maxRPM > minRPM ? min(max((rpm - minRPM) / (maxRPM - minRPM), 0), 1) : 0 }
}

struct SensorStats {
    var cpuTemp: Double?        // average of CPU die sensors, °C
    var cpuTempMax: Double?
    var gpuTemp: Double?
    var ssdTemp: Double?
    var batteryTemp: Double?
    var fans: [Fan] = []
    var hasFans = false         // fanless Macs (e.g. MacBook Air) report 0 fans
}

// MARK: - Private IOHIDEventSystem API (how Apple Silicon exposes its temperature sensors)

@_silgen_name("IOHIDEventSystemClientCreate")
private func hidClientCreate(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func hidClientSetMatching(_ client: CFTypeRef, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func hidClientCopyServices(_ client: CFTypeRef) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func hidServiceCopyProperty(_ service: CFTypeRef, _ key: CFString) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func hidServiceCopyEvent(_ service: CFTypeRef, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventGetFloatValue")
private func hidEventGetFloatValue(_ event: CFTypeRef, _ field: Int32) -> Double

final class SensorReader {
    private static let temperatureEventType: Int64 = 15            // kIOHIDEventTypeTemperature
    private static let temperatureField: Int32 = 15 << 16          // kIOHIDEventFieldTemperatureLevel

    private let smc = SMC()
    private var hidClient: CFTypeRef?
    private var hidServices: [(name: String, service: CFTypeRef)] = []

    init() {
        guard let client = hidClientCreate(kCFAllocatorDefault)?.takeRetainedValue() else { return }
        // Apple vendor usage page 0xff00, usage 5 = temperature sensors.
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = hidClientSetMatching(client, matching)
        hidClient = client
        if let services = hidClientCopyServices(client)?.takeRetainedValue() as? [CFTypeRef] {
            for s in services {
                if let name = hidServiceCopyProperty(s, "Product" as CFString)?.takeRetainedValue() as? String {
                    hidServices.append((name, s))
                }
            }
        }
    }

    /// Every named sensor and its current reading in °C (used by `--dump`).
    func allTemperatures() -> [(String, Double)] {
        var out: [(String, Double)] = []
        for (name, s) in hidServices {
            guard let event = hidServiceCopyEvent(s, Self.temperatureEventType, 0, 0)?.takeRetainedValue() else { continue }
            let t = hidEventGetFloatValue(event, Self.temperatureField)
            if t > 0 && t < 150 { out.append((name, t)) }
        }
        return out
    }

    func read() -> SensorStats {
        var stats = SensorStats()
        let temps = allTemperatures()

        func pick(_ matches: (String) -> Bool) -> [Double] {
            temps.filter { matches($0.0) }.map(\.1)
        }
        // Apple Silicon sensor names vary by chip generation:
        //   M1: "PMU tdie1…" ; M2+: "pACC MTR Temp Sensor…", "eACC MTR…", "GPU MTR Temp Sensor…"
        var cpu = pick { $0.contains("ACC MTR") || $0.contains("tdie") }
        var gpu = pick { $0.contains("GPU MTR") || ($0.hasPrefix("PMU TP") && $0.hasSuffix("g")) }
        let ssd = pick { $0.hasPrefix("NAND") }
        let battery = pick { $0.lowercased().contains("gas gauge") || $0.lowercased().contains("battery") }

        // Intel Macs: fall back to classic SMC temperature keys.
        if cpu.isEmpty, let smc {
            cpu = ["TC0P", "TC0D", "TC0E", "TC0F", "TC1C", "TC2C", "TC3C", "TC4C"]
                .compactMap { smc.read($0) }.filter { $0 > 0 && $0 < 150 }
        }
        if gpu.isEmpty, let smc {
            gpu = ["TG0P", "TG0D"].compactMap { smc.read($0) }.filter { $0 > 0 && $0 < 150 }
        }

        func avg(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        stats.cpuTemp = avg(cpu)
        stats.cpuTempMax = cpu.max()
        stats.gpuTemp = avg(gpu)
        stats.ssdTemp = ssd.max()
        stats.batteryTemp = avg(battery)

        if let smc, let count = smc.read("FNum"), count > 0 {
            stats.hasFans = true
            for i in 0..<min(Int(count), 4) {
                let rpm = smc.read("F\(i)Ac") ?? 0
                stats.fans.append(Fan(id: i, rpm: max(rpm, 0),
                                      minRPM: smc.read("F\(i)Mn") ?? 0,
                                      maxRPM: smc.read("F\(i)Mx") ?? 0))
            }
        }
        return stats
    }
}
