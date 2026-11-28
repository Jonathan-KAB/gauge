import AppKit

// Plain AppKit entry point: Gauge is a menu bar accessory (status item + popover), so it has no
// SwiftUI App scenes. Command-line tool modes run first and exit.
Dump.runIfRequested()
Bench.runIfRequested()
MainActor.assumeIsolated {
    Snapshot.runIfRequested()
    IconExporter.runIfRequested()
    MenuBarPreview.runIfRequested()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
