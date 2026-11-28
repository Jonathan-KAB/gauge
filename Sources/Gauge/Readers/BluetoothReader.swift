import Foundation
import IOKit

struct PeripheralBattery: Identifiable {
    var id: String { name }
    var name: String
    var percent: Int
}

/// Battery levels of Bluetooth HID peripherals (Magic Keyboard / Mouse / Trackpad, many game controllers).
/// Read straight from the IORegistry, so it needs no Bluetooth permission prompt.
final class BluetoothReader {
    func read() -> [PeripheralBattery] {
        var result: [String: Int] = [:]
        for cls in ["AppleDeviceManagementHIDEventService", "IOHIDDevice"] {
            forEachIOService(cls) { _, p in
                guard let pct = p.int("BatteryPercent"),
                      let name = (p["Product"] as? String) ?? (p["DeviceName"] as? String) else { return }
                result[name] = pct
            }
        }
        return result.map { PeripheralBattery(name: $0.key, percent: $0.value) }
            .sorted { $0.name < $1.name }
    }
}
