import Foundation

enum Format {
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func bytes(_ value: some BinaryInteger) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    static func diskBytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    /// Compact rate like "1.2 MB/s"; `short` drops the "/s" for the menu bar.
    static func rate(_ bytesPerSec: Double, short: Bool = false) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = bytesPerSec
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        let num = (v < 10 && i > 0) ? String(format: "%.1f", v) : String(format: "%.0f", v)
        return short ? "\(num)\(units[i].prefix(1))" : "\(num) \(units[i])/s"
    }

    static func temp(_ c: Double) -> String { "\(Int(c.rounded()))°" }

    static func rpm(_ v: Double) -> String { "\(Int(v.rounded()))" }

    static func duration(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    static func uptime() -> String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }
}

extension ProcessInfo.ThermalState {
    var label: String {
        switch self {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }
}
