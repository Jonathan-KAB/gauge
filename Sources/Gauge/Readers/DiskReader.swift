import Foundation
import IOKit

struct Volume: Identifiable {
    var id: String { path }
    var name: String
    var path: String
    var total: Int64
    var available: Int64
    var isRemovable: Bool
    var used: Int64 { max(total - available, 0) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct DiskStats {
    var volumes: [Volume] = []
    var readPerSec: Double = 0
    var writePerSec: Double = 0
}

final class DiskReader {
    private var lastRead: UInt64 = 0
    private var lastWrite: UInt64 = 0
    private var lastTime: Date?

    private var cachedVolumes: [Volume] = []

    func read(includeVolumes: Bool = true) -> DiskStats {
        var stats = DiskStats()
        if includeVolumes || cachedVolumes.isEmpty { cachedVolumes = volumes() }
        stats.volumes = cachedVolumes

        // Cumulative I/O across all block storage drivers.
        var read: UInt64 = 0, write: UInt64 = 0
        forEachIOService("IOBlockStorageDriver") { _, props in
            if let s = props["Statistics"] as? [String: Any] {
                read += UInt64(s.int("Bytes (Read)") ?? 0)
                write += UInt64(s.int("Bytes (Write)") ?? 0)
            }
        }
        let now = Date()
        if let lastTime {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0 {
                stats.readPerSec = read >= lastRead ? Double(read - lastRead) / dt : 0
                stats.writePerSec = write >= lastWrite ? Double(write - lastWrite) / dt : 0
            }
        }
        lastRead = read; lastWrite = write; lastTime = now
        return stats
    }

    private func volumes() -> [Volume] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeAvailableCapacityKey, .volumeIsRemovableKey,
                                      .volumeIsEjectableKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.volumeIsBrowsable ?? true,
                  let total = v.volumeTotalCapacity, total > 0 else { return nil }
            let avail = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
            return Volume(name: v.volumeName ?? url.lastPathComponent,
                          path: url.path,
                          total: Int64(total),
                          available: avail,
                          isRemovable: (v.volumeIsRemovable ?? false) || (v.volumeIsEjectable ?? false))
        }
    }
}
