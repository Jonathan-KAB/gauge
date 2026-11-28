import Foundation
import IOKit

/// Minimal read-only client for the System Management Controller (fans, and temperatures on Intel Macs).
/// Reading SMC keys does not require root.
final class SMC {
    // Mirrors the kernel's SMCParamStruct (80 bytes). The explicit `padding` keeps Swift's
    // layout identical to C, since Swift would otherwise pack `result` into keyInfo's tail padding.
    private struct Param {
        struct Version { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
        struct PLimit { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
        struct KeyInfo { var dataSize: UInt32 = 0, dataType: UInt32 = 0; var attributes: UInt8 = 0 }
        typealias Bytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                           UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                           UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                           UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
        var key: UInt32 = 0
        var version = Version()
        var pLimit = PLimit()
        var keyInfo = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private static let handleYPCEvent: UInt32 = 2
    private static let cmdReadKey: UInt8 = 5
    private static let cmdGetKeyInfo: UInt8 = 9

    private var connection: io_connect_t = 0
    private var infoCache: [UInt32: Param.KeyInfo] = [:]

    init?() {
        guard MemoryLayout<Param>.size == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit { if connection != 0 { IOServiceClose(connection) } }

    private func call(_ input: inout Param) -> Param? {
        var output = Param()
        var outSize = MemoryLayout<Param>.stride
        let kr = IOConnectCallStructMethod(connection, Self.handleYPCEvent,
                                           &input, MemoryLayout<Param>.stride, &output, &outSize)
        return kr == KERN_SUCCESS && output.result == 0 ? output : nil
    }

    private static func fourCC(_ s: String) -> UInt32 {
        s.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// Reads a key and decodes the common numeric SMC types into a Double.
    func read(_ key: String) -> Double? {
        let code = Self.fourCC(key)
        let info: Param.KeyInfo
        if let cached = infoCache[code] {
            info = cached
        } else {
            var p = Param(); p.key = code; p.data8 = Self.cmdGetKeyInfo
            guard let out = call(&p) else { return nil }
            info = out.keyInfo
            infoCache[code] = info
        }
        var p = Param(); p.key = code; p.keyInfo.dataSize = info.dataSize; p.data8 = Self.cmdReadKey
        guard let out = call(&p) else { return nil }
        let b = withUnsafeBytes(of: out.bytes) { Array($0.prefix(Int(info.dataSize))) }
        return Self.decode(type: info.dataType, bytes: b)
    }

    private static func decode(type: UInt32, bytes b: [UInt8]) -> Double? {
        switch type {
        case fourCC("flt "):
            guard b.count >= 4 else { return nil }
            return Double(Float(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
        case fourCC("fpe2"):
            guard b.count >= 2 else { return nil }
            return Double(UInt16(b[0]) << 8 | UInt16(b[1])) / 4
        case fourCC("sp78"):
            guard b.count >= 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) / 256
        case fourCC("ui8 "):
            return b.first.map(Double.init)
        case fourCC("ui16"):
            guard b.count >= 2 else { return nil }
            return Double(UInt16(b[0]) << 8 | UInt16(b[1]))
        case fourCC("ui32"):
            guard b.count >= 4 else { return nil }
            return Double(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
        default:
            return nil
        }
    }
}
