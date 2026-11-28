import Foundation

struct ProcessEntry: Identifiable {
    var id: Int32 { pid }
    var pid: Int32
    var name: String
    var cpu: Double        // percent of one core, like Activity Monitor
    var memory: UInt64     // resident bytes
}

/// Uses /bin/ps (setuid root on macOS) so we can see every process without elevated privileges.
final class ProcessReader: @unchecked Sendable {
    func read(limit: Int = 6) -> (byCPU: [ProcessEntry], byMemory: [ProcessEntry]) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return ([], []) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()

        let ownPID = ProcessInfo.processInfo.processIdentifier
        var entries: [ProcessEntry] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), pid != ownPID,
                  let cpu = Double(parts[1]), let rss = UInt64(parts[2]) else { continue }
            entries.append(ProcessEntry(pid: pid, name: String(parts[3]), cpu: cpu, memory: rss * 1024))
        }
        let byCPU = entries.sorted { $0.cpu > $1.cpu }.prefix(limit)
        let byMem = entries.sorted { $0.memory > $1.memory }.prefix(limit)
        return (Array(byCPU), Array(byMem))
    }
}
