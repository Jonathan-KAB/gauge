import Foundation

/// `Gauge --bench` times each reader so performance regressions are easy to spot.
enum Bench {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--bench") else { return }
        func time(_ name: String, _ n: Int = 10, _ body: () -> Void) {
            let start = Date()
            for _ in 0..<n { body() }
            print(String(format: "%-10@ %7.2f ms", name as NSString, Date().timeIntervalSince(start) * 1000 / Double(n)))
        }
        let cpu = CPUReader(), mem = MemoryReader(), disk = DiskReader(), net = NetworkReader()
        let bat = BatteryReader(), gpu = GPUReader(), procs = ProcessReader(), bt = BluetoothReader(), sensors = SensorReader()
        time("cpu") { _ = cpu.read() }
        time("memory") { _ = mem.read() }
        time("disk") { _ = disk.read() }
        time("network") { _ = net.read() }
        time("battery") { _ = bat.read() }
        time("gpu") { _ = gpu.read() }
        time("processes") { _ = procs.read() }
        time("bluetooth") { _ = bt.read() }
        time("sensors") { _ = sensors.read() }
        exit(0)
    }
}
