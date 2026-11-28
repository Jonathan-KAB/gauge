import Foundation
import SwiftUI

struct Sample: Identifiable {
    let id: Int
    let value: Double
}

/// Fixed-size rolling history used by the sparklines.
struct History {
    private(set) var samples: [Sample] = []
    private var counter = 0
    let capacity: Int

    init(capacity: Int = 90) { self.capacity = capacity }

    mutating func append(_ v: Double) {
        samples.append(Sample(id: counter, value: v))
        counter += 1
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
    }
    var max: Double { samples.map(\.value).max() ?? 0 }
}

@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()

    @Published var cpu = CPUStats()
    @Published var memory = MemoryStats()
    @Published var disk = DiskStats()
    @Published var network = NetworkStats()
    @Published var battery = BatteryStats()
    @Published var gpu = GPUStats()
    @Published var topCPU: [ProcessEntry] = []
    @Published var topMemory: [ProcessEntry] = []
    @Published var peripherals: [PeripheralBattery] = []
    @Published var thermal: ProcessInfo.ThermalState = .nominal
    @Published var sensors = SensorStats()
    @Published var cpuTempHistory = History()

    @Published var cpuHistory = History()
    @Published var gpuHistory = History()
    @Published var memoryHistory = History()
    @Published var downHistory = History()
    @Published var upHistory = History()

    private let cpuReader = CPUReader()
    private let memoryReader = MemoryReader()
    private let diskReader = DiskReader()
    private let networkReader = NetworkReader()
    private let batteryReader = BatteryReader()
    private let gpuReader = GPUReader()
    private let processReader = ProcessReader()
    private let bluetoothReader = BluetoothReader()
    private let sensorReader = SensorReader()
    private let backgroundQueue = DispatchQueue(label: "gauge.processes", qos: .utility)

    private var timer: Timer?
    private var tick = 0

    /// True while the popover is open. Detail-only work (process list) runs only then.
    var detailed = false {
        didSet { if detailed && !oldValue { refreshProcesses() } }
    }

    /// Called after every sample (the menu bar uses it to start its tween).
    var onSample: (() -> Void)?

    var interval: TimeInterval = 2 {
        didSet { if oldValue != interval { start() } }
    }

    init() {
        interval = UserDefaults.standard.object(forKey: "refreshInterval") as? Double ?? 2
        _ = cpuReader.read()   // prime deltas
        start()
    }

    func start() {
        timer?.invalidate()
        sample()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func sample() {
        cpu = cpuReader.read()
        memory = memoryReader.read()
        network = networkReader.read()
        disk = diskReader.read(includeVolumes: tick % 5 == 0 || detailed)
        gpu = gpuReader.read()
        thermal = ProcessInfo.processInfo.thermalState
        // ~35 HID sensor reads cost tens of ms; temperatures move slowly, so sample every 3rd tick.
        if tick % 3 == 0 || detailed {
            sensors = sensorReader.read()
            if let t = sensors.cpuTemp { cpuTempHistory.append(t) }
        }

        cpuHistory.append(cpu.total)
        memoryHistory.append(memory.usedFraction)
        downHistory.append(network.downPerSec)
        upHistory.append(network.upPerSec)
        if let g = gpu.utilization { gpuHistory.append(g) }

        if tick % 5 == 0 { battery = batteryReader.read() }
        if tick % 15 == 0 { peripherals = bluetoothReader.read() }

        if detailed { refreshProcesses() }
        tick += 1
        onSample?()
    }

    private func refreshProcesses() {
        let reader = processReader
        backgroundQueue.async { [weak self] in
            let result = reader.read()
            Task { @MainActor in
                self?.topCPU = result.byCPU
                self?.topMemory = result.byMemory
            }
        }
    }
}
