import AppKit
import Foundation

/// `Gauge --dump` prints one snapshot of every reader to stdout and exits. Handy for debugging and scripting.
enum Dump {
    static func runIfRequested() {
        if CommandLine.arguments.contains("--wallpaper-palette") {
            for screen in NSScreen.screens {
                guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { continue }
                print(url.path)
                if let t = WallpaperPalette.theme(from: url) {
                    for (name, kp) in Theme.roles { print("  \(name.padding(toLength: 20, withPad: " ", startingAt: 0)) #\(t[keyPath: kp].hex)") }
                } else { print("  (unreadable)") }
            }
            exit(0)
        }
        guard CommandLine.arguments.contains("--dump") else { return }
        let cpuR = CPUReader(), diskR = DiskReader(), netR = NetworkReader()
        _ = cpuR.read(); _ = diskR.read(); _ = netR.read()
        Thread.sleep(forTimeInterval: 1)
        let cpu = cpuR.read(), mem = MemoryReader().read(), disk = diskR.read(), net = netR.read()
        let bat = BatteryReader().read(), gpu = GPUReader().read()
        let procs = ProcessReader().read(limit: 3), bt = BluetoothReader().read()

        print("CPU      \(Format.percent(cpu.total)) (user \(Format.percent(cpu.user)), sys \(Format.percent(cpu.system))), \(cpu.coreCount) cores, load \(String(format: "%.2f %.2f %.2f", cpu.load.0, cpu.load.1, cpu.load.2))")
        print("GPU      \(gpu.name ?? "?") \(gpu.utilization.map(Format.percent) ?? "n/a")")
        print("Memory   \(Format.bytes(mem.used)) / \(Format.bytes(mem.total)) — app \(Format.bytes(mem.app)), wired \(Format.bytes(mem.wired)), compressed \(Format.bytes(mem.compressed)), swap \(Format.bytes(mem.swapUsed)), pressure \(mem.pressure.label)")
        print("Network  \(net.primaryInterface ?? "-") \(net.localIP ?? "") ↓\(Format.rate(net.downPerSec)) ↑\(Format.rate(net.upPerSec)) (boot: ↓\(Format.diskBytes(Int64(net.totalDown))) ↑\(Format.diskBytes(Int64(net.totalUp))))")
        print("Disk I/O R \(Format.rate(disk.readPerSec)) W \(Format.rate(disk.writePerSec))")
        for v in disk.volumes { print("Volume   \(v.name): \(Format.diskBytes(v.available)) free of \(Format.diskBytes(v.total))\(v.isRemovable ? " (removable)" : "")") }
        if bat.present {
            print("Battery  \(Format.percent(bat.charge)) charging=\(bat.isCharging) ac=\(bat.onAC) health=\(bat.health.map(Format.percent) ?? "?") cycles=\(bat.cycleCount.map(String.init) ?? "?") temp=\(bat.temperatureC.map { String(format: "%.1f°C", $0) } ?? "?") watts=\(bat.watts.map { String(format: "%.1f", $0) } ?? "?") remaining=\(bat.minutesRemaining.map(Format.duration) ?? "-")")
        } else { print("Battery  none") }
        let sensorR = SensorReader()
        let sensors = sensorR.read()
        print("Temps    CPU avg \(sensors.cpuTemp.map { String(format: "%.1f", $0) } ?? "?") max \(sensors.cpuTempMax.map { String(format: "%.1f", $0) } ?? "?") | GPU \(sensors.gpuTemp.map { String(format: "%.1f", $0) } ?? "?") | SSD \(sensors.ssdTemp.map { String(format: "%.1f", $0) } ?? "?") | Battery \(sensors.batteryTemp.map { String(format: "%.1f", $0) } ?? "?")")
        for f in sensors.fans { print("Fan \(f.id)    \(Int(f.rpm)) rpm (min \(Int(f.minRPM)), max \(Int(f.maxRPM)))") }
        if CommandLine.arguments.contains("--sensors") {
            for (n, t) in sensorR.allTemperatures().sorted(by: { $0.0 < $1.0 }) { print(String(format: "  %-28@ %.1f", n as NSString, t)) }
        }
        for p in bt { print("Device   \(p.name): \(p.percent)%") }
        for p in procs.byCPU { print("Top CPU  \(p.name) \(p.cpu)%") }
        for p in procs.byMemory { print("Top Mem  \(p.name) \(Format.bytes(p.memory))") }
        exit(0)
    }
}

import AppKit
import SwiftUI

/// `Gauge --snapshot out.png` renders the popover off-screen (used for README screenshots / layout checks).
@MainActor
enum Snapshot {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        PopoverView.machineNameOverride = "MacBook Pro"
        _ = ThemeStore.shared   // kick off wallpaper extraction while we sample
        let monitor = Monitor()
        monitor.detailed = true
        for _ in 0..<40 { Thread.sleep(forTimeInterval: 0.15); monitor.sample() }
        Thread.sleep(forTimeInterval: 0.5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))   // let process list land
        let view = PopoverView().environmentObject(monitor)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, args.contains("--light") ? .light : .dark)
        let renderer = ImageRenderer(content: ScrollViewFlattener { view })
        renderer.scale = 2
        if let img = renderer.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: args[i + 1]))
        }
        exit(0)
    }
}

/// ImageRenderer can't draw ScrollView contents; this flag tells PopoverView to lay out flat.
struct ScrollViewFlattener<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { content.environment(\.flattenScroll, true) }
}

private struct FlattenScrollKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var flattenScroll: Bool {
        get { self[FlattenScrollKey.self] }
        set { self[FlattenScrollKey.self] = newValue }
    }
}

/// `Gauge --menubar-png out.png` renders the menu bar readout in several modes onto one sheet.
@MainActor
enum MenuBarPreview {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--menubar-png"), i + 1 < args.count else { return }
        _ = ThemeStore.shared
        let monitor = Monitor()
        for _ in 0..<4 { Thread.sleep(forTimeInterval: 0.3); monitor.sample() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let v = BarValues(monitor)
        var rows: [(NSImage, Bool)] = []
        for style in [BarStyle.bars, .barsAndValues, .values] {
            for (dark, colored) in [(true, true), (false, true), (true, false)] {
                var o = StatusBarRenderer.Options.current(dark: dark, colored: colored)
                o.style = style; o.showNetwork = true; o.showFan = true
                rows.append((StatusBarRenderer.image(v, o, scale: 2), dark))
            }
        }
        let w = rows.map(\.0.size.width).max()! + 20, rowH: CGFloat = 30
        let sheet = NSImage(size: NSSize(width: w, height: rowH * CGFloat(rows.count)), flipped: true) { _ in
            for (n, (img, dark)) in rows.enumerated() {
                (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: CGFloat(n) * rowH, width: w, height: rowH).fill()
                if img.isTemplate {
                    // Emulate macOS tinting a template image white on a dark bar.
                    let tinted = NSImage(size: img.size, flipped: false) { r in
                        img.draw(in: r); NSColor.white.set(); r.fill(using: .sourceAtop); return true
                    }
                    tinted.draw(in: NSRect(x: 10, y: CGFloat(n) * rowH + 4, width: img.size.width, height: img.size.height))
                } else {
                    img.draw(in: NSRect(x: 10, y: CGFloat(n) * rowH + 4, width: img.size.width, height: img.size.height))
                }
            }
            return true
        }
        if let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            rep.size = sheet.size
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1]))
        }
        exit(0)
    }
}

/// `Gauge --icon-sheet out.png` renders the app icon for every theme side by side.
@MainActor
enum IconSheet {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--icon-sheet"), i + 1 < args.count else { return }
        var items: [(String, IconPalette)] = Theme.presets.map { ($0.name, IconPalette.forTheme($0.theme, id: $0.id)) }
        if let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen),
           let t = WallpaperPalette.theme(from: url) {
            items.append(("Wallpaper", IconPalette.forTheme(t, id: "wallpaper")))
        }
        let sheet = VStack(alignment: .leading, spacing: 10) {
            ForEach(IconStyle.allCases) { style in
                HStack(spacing: 14) {
                    Text(style.label).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 60, alignment: .leading)
                    ForEach(items.indices, id: \.self) { n in
                        AppIconView(palette: items[n].1, style: style).scaleEffect(96.0 / 1024).frame(width: 96, height: 96)
                    }
                }
            }
            HStack(spacing: 14) {
                Spacer().frame(width: 60)
                ForEach(items.indices, id: \.self) { n in
                    Text(items[n].0).font(.system(size: 12)).foregroundStyle(.white).frame(width: 96)
                }
            }
        }
        .padding(16)
        .background(Color(white: 0.18))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let cg = renderer.cgImage {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: args[i + 1]))
        }
        exit(0)
    }
}
