import AppKit

// Plain AppKit entry point: Gauge is a menu bar accessory (status item + popover), so it has no
// SwiftUI App scenes. Command-line tool modes run first and exit.
Dump.runIfRequested()
Bench.runIfRequested()
MainActor.assumeIsolated {
    Snapshot.runIfRequested()
    IconExporter.runIfRequested()
    MenuBarPreview.runIfRequested()
    IconSheet.runIfRequested()
    Banner.runIfRequested()
    ArtQR.runIfRequested()
}

// `Gauge --check-updates [as-version]` prints what the update checker sees and exits.
if let i = CommandLine.arguments.firstIndex(of: "--check-updates") {
    let pretend = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : nil
    Task { @MainActor in
        let checker = UpdateChecker.shared
        await checker.check(userInitiated: false)
        let current = pretend ?? checker.currentVersion
        print("latest:  \(checker.latest?.version ?? "?")  (\(checker.latest?.pageURL.absoluteString ?? "-"))")
        print("current: \(current)")
        print("newer:   \(checker.latest.map { UpdateChecker.isNewer($0.version, than: current) } ?? false)")
        print("status:  \(checker.status ?? "-")")
        // The releases an update offer would list, and their notes as the alert gets them.
        for r in checker.recent where UpdateChecker.isNewer(r.version, than: current) {
            print("\n--- \(r.version) (\(r.date.map { "\($0)" } ?? "no date"))\n\(r.notes.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        exit(0)
    }
    RunLoop.main.run()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
