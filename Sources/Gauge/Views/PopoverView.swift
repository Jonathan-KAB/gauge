import AppKit
import SwiftUI

/// The menu bar panel, laid out like Monterey's Control Center: a header with round action
/// buttons, a ring-gauge overview, then translucent modules with compact stat tiles.
struct PopoverView: View {
    /// Rendered images (banner, snapshots) use a generic name instead of the real computer name.
    nonisolated(unsafe) static var machineNameOverride: String?

    @EnvironmentObject var m: Monitor
    @AppStorage("processSort") private var processSort = 0
    @Environment(\.flattenScroll) private var flattenScroll
    @ObservedObject private var themeStore = ThemeStore.shared
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)
            scrolling {
                VStack(spacing: 10) {
                    if updates.updateAvailable, let latest = updates.latest { updateBanner(latest) }
                    overview
                    cpuModule
                    if m.gpu.utilization != nil { gpuModule }
                    memoryModule
                    if m.sensors.cpuTemp != nil || m.sensors.hasFans { sensorsModule }
                    networkModule
                    diskModule
                    if m.battery.present { batteryModule }
                    if !m.peripherals.isEmpty { devicesModule }
                    processesModule
                }
                .padding(.horizontal, 10)
                .padding(.top, 2)          // room for the first module's shadow
                .padding(.bottom, 12)
            }
        }
        .frame(width: 340)
        .background {
            if themeStore.tintPanel {
                LinearGradient(colors: [Color.cpu.opacity(0.18), Color.gpu.opacity(0.08), .clear],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .onAppear { themeStore.refreshWallpaperIfNeeded() }
    }

    @ViewBuilder
    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        if flattenScroll { content() } else { ScrollView(showsIndicators: false) { content() }.frame(height: 620) }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(PopoverView.machineNameOverride ?? Host.current().localizedName ?? "This Mac").font(.system(size: 13, weight: .semibold))
                Text("Up \(Format.uptime())").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            CircleButton(symbol: "chart.bar.xaxis", help: "Open Activity Monitor") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            CircleButton(symbol: "gearshape", help: "Settings") { SettingsWindow.shared.show(monitor: m) }
            CircleButton(symbol: "power", help: "Quit Gauge") { NSApp.terminate(nil) }
        }
    }

    // MARK: Update banner

    private func updateBanner(_ release: UpdateChecker.Release) -> some View {
        HStack(spacing: 9) {
            IconBadge(symbol: "arrow.down", tint: .accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("Update available").font(.system(size: 13, weight: .semibold))
                Text("Gauge \(release.version) · you have \(updates.currentVersion)")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Details") { updates.presentUpdateAlert(release) }
                .controlSize(.small)
        }
        .padding(12)
        .moduleBackground()
    }

    // MARK: Overview rings

    private var overview: some View {
        HStack(spacing: 0) {
            Ring(fraction: m.cpu.total, tint: .cpu, label: "CPU", value: Format.percent(m.cpu.total))
            if let g = m.gpu.utilization {
                Ring(fraction: g, tint: .gpu, label: "GPU", value: Format.percent(g))
            }
            Ring(fraction: m.memory.usedFraction, tint: .memoryApp, label: "Memory",
                 value: Format.percent(m.memory.usedFraction))
            if let t = m.sensors.cpuTemp {
                Ring(fraction: (t - 20) / 80, tint: .temperature(t), label: "Temp", value: Format.temp(t))
            } else if m.battery.present {
                Ring(fraction: m.battery.charge, tint: .battery, label: "Battery", value: Format.percent(m.battery.charge))
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .moduleBackground()
    }

    // MARK: Modules

    private var cpuModule: some View {
        let c = m.cpu
        return Module(title: "Processor", symbol: "cpu", tint: .cpu,
                      subtitle: "\(c.coreCount) cores", value: Format.percent(c.total)) {
            Sparkline(history: m.cpuHistory, tint: .cpu, height: 34)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(c.perCore.indices, id: \.self) { i in
                    let v = c.perCore[i]
                    GeometryReader { geo in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Color.load(v))
                                .frame(height: max(geo.size.height * v, 2))
                        }
                    }
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .animation(.easeInOut(duration: 0.5), value: v)
                }
            }
            .frame(height: 26)
            Tiles(items: [
                Tile(label: "User", value: Format.percent(c.user), color: .cpu),
                Tile(label: "System", value: Format.percent(c.system), color: .cpuSystem),
                Tile(label: "Load (1m)", value: String(format: "%.2f", c.load.0)),
            ])
        }
    }

    private var gpuModule: some View {
        Module(title: "Graphics", symbol: "square.stack.3d.up.fill", tint: .gpu,
               subtitle: [m.gpu.name, m.sensors.gpuTemp.map { Format.temp($0) + "C" }].compactMap { $0 }.joined(separator: " · "),
               value: Format.percent(m.gpu.utilization ?? 0)) {
            Sparkline(history: m.gpuHistory, tint: .gpu, height: 30)
        }
    }

    private var memoryModule: some View {
        let mem = m.memory
        let total = Double(max(mem.total, 1))
        let pressureColor: Color = mem.pressure == .normal ? .good : mem.pressure == .warning ? .warn : .bad
        return Module(title: "Memory", symbol: "memorychip", tint: .memoryApp,
                      subtitle: "\(Format.bytes(mem.used)) of \(Format.bytes(mem.total))",
                      value: Format.percent(mem.usedFraction)) {
            SegmentedBar(segments: [
                (Double(mem.app) / total, .memoryApp),
                (Double(mem.wired) / total, .memoryWired),
                (Double(mem.compressed) / total, .memoryCompressed),
            ], height: 10)
            Tiles(items: [
                Tile(label: "App", value: Format.bytes(mem.app), color: .memoryApp),
                Tile(label: "Wired", value: Format.bytes(mem.wired), color: .memoryWired),
                Tile(label: "Compressed", value: Format.bytes(mem.compressed), color: .memoryCompressed),
                Tile(label: "Cached", value: Format.bytes(mem.cached)),
                Tile(label: "Swap", value: Format.bytes(mem.swapUsed)),
                Tile(label: "Pressure", value: mem.pressure.label, color: pressureColor),
            ])
        }
    }

    private var sensorsModule: some View {
        let s = m.sensors
        var temps: [Tile] = []
        if let t = s.cpuTemp { temps.append(Tile(label: "CPU", value: Format.temp(t) + "C", color: .temperature(t))) }
        if let t = s.cpuTempMax { temps.append(Tile(label: "Hottest core", value: Format.temp(t) + "C", color: .temperature(t))) }
        if let t = s.gpuTemp { temps.append(Tile(label: "GPU", value: Format.temp(t) + "C", color: .temperature(t))) }
        if let t = s.ssdTemp { temps.append(Tile(label: "SSD", value: Format.temp(t) + "C", color: .temperature(t))) }
        if let t = s.batteryTemp { temps.append(Tile(label: "Battery", value: Format.temp(t) + "C", color: .temperature(t))) }
        temps.append(Tile(label: "Thermal", value: m.thermal.label,
                          color: m.thermal == .nominal ? .good : m.thermal == .fair ? .warn : .bad))

        return Module(title: "Sensors", symbol: "thermometer.medium", tint: .sensors,
                      subtitle: s.fans.isEmpty ? "Temperatures" : "Temperatures & fans",
                      value: s.cpuTemp.map { Format.temp($0) }) {
            if !m.cpuTempHistory.samples.isEmpty {
                Sparkline(history: m.cpuTempHistory, tint: .sensors, upperBound: 110, height: 26)
            }
            Tiles(items: temps)
            ForEach(s.fans) { fan in
                HStack(spacing: 8) {
                    Image(systemName: "fan.fill").font(.system(size: 11)).foregroundStyle(Color.fan)
                        .frame(width: 14)
                    Text(s.fans.count > 1 ? "Fan \(fan.id + 1)" : "Fan").font(.system(size: 11))
                    Bar(fraction: fan.maxRPM > 0 ? fan.rpm / fan.maxRPM : 0, tint: .fan, height: 5)
                    Text(fan.rpm < 1 ? "Off" : "\(Format.rpm(fan.rpm)) rpm")
                        .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 66, alignment: .trailing)
                }
            }
        }
    }

    private var networkModule: some View {
        let n = m.network
        return Module(title: "Network", symbol: "network", tint: .download,
                      subtitle: [n.primaryInterface, n.localIP].compactMap { $0 }.joined(separator: " · ")) {
            DualSparkline(a: m.downHistory, b: m.upHistory, tintA: .download, tintB: .upload, height: 34)
            Tiles(items: [
                Tile(label: "Download", value: Format.rate(n.downPerSec), color: .download),
                Tile(label: "Upload", value: Format.rate(n.upPerSec), color: .upload),
                Tile(label: "Since boot", value: Format.diskBytes(Int64(n.totalDown + n.totalUp))),
            ])
        }
    }

    private var diskModule: some View {
        Module(title: "Storage", symbol: "internaldrive.fill", tint: .disk,
               subtitle: m.sensors.ssdTemp.map { "SSD " + Format.temp($0) + "C" }) {
            ForEach(m.disk.volumes) { v in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(v.name).font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text("\(Format.diskBytes(v.available)) available")
                            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Bar(fraction: v.usedFraction, tint: .load(v.usedFraction), height: 8)
                }
                .contentShape(Rectangle())
                .contextMenu {
                    Button("Show in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: v.path)) }
                }
            }
            Tiles(items: [
                Tile(label: "Read", value: Format.rate(m.disk.readPerSec), color: .diskRead),
                Tile(label: "Write", value: Format.rate(m.disk.writePerSec), color: .diskWrite),
            ], columns: 3)
        }
    }

    private var batteryModule: some View {
        let b = m.battery
        let state = b.isCharging ? "Charging" : b.onAC ? "Power adapter" : "On battery"
        var tiles: [Tile] = []
        if let mins = b.minutesRemaining {
            tiles.append(Tile(label: b.isCharging ? "Until full" : "Remaining", value: Format.duration(minutes: mins)))
        }
        if let h = b.health { tiles.append(Tile(label: "Health", value: Format.percent(h), color: h > 0.8 ? .good : .warn)) }
        if let c = b.cycleCount { tiles.append(Tile(label: "Cycles", value: "\(c)")) }
        if let w = b.watts, abs(w) > 0.05 {
            tiles.append(Tile(label: w < 0 ? "Power draw" : "Charging", value: String(format: "%.1f W", abs(w))))
        }
        if let a = b.adapterWatts, b.onAC { tiles.append(Tile(label: "Adapter", value: "\(a) W")) }
        if let t = b.temperatureC ?? m.sensors.batteryTemp {
            tiles.append(Tile(label: "Temp", value: String(format: "%.0f°C", t), color: .temperature(t)))
        }
        if let cond = b.condition, cond != "Good" { tiles.append(Tile(label: "Condition", value: cond, color: .warn)) }

        return Module(title: "Battery", symbol: batterySymbol(charge: b.charge, charging: b.isCharging),
                      tint: .battery, subtitle: state, value: Format.percent(b.charge)) {
            Bar(fraction: b.charge, tint: b.charge < 0.2 ? .bad : .battery, height: 8)
            Tiles(items: tiles)
        }
    }

    private var devicesModule: some View {
        Module(title: "Devices", symbol: "keyboard.fill", tint: .devices, subtitle: "Bluetooth batteries") {
            ForEach(m.peripherals) { p in
                HStack(spacing: 8) {
                    Image(systemName: deviceSymbol(p.name)).font(.system(size: 11)).foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text(p.name).font(.system(size: 11)).lineLimit(1)
                    Spacer()
                    Bar(fraction: Double(p.percent) / 100, tint: p.percent < 20 ? .bad : .devices, height: 5)
                        .frame(width: 60)
                    Text("\(p.percent)%").font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                        .frame(width: 34, alignment: .trailing)
                }
            }
        }
    }

    private var processesModule: some View {
        Module(title: "Top Processes", symbol: "list.bullet", tint: .processes) {
            Picker("", selection: $processSort) {
                Text("CPU").tag(0)
                Text("Memory").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            let list = processSort == 0 ? m.topCPU : m.topMemory
            VStack(spacing: 6) {
                ForEach(list) { p in
                    HStack {
                        Text(p.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(processSort == 0 ? String(format: "%.1f%%", p.cpu) : Format.bytes(p.memory))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11))
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Quit \(p.name)") { kill(p.pid, SIGTERM) }
                        Button("Force Quit \(p.name)") { kill(p.pid, SIGKILL) }
                    }
                }
            }
        }
    }

    private func deviceSymbol(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("keyboard") { return "keyboard.fill" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left.fill" }
        if n.contains("mouse") { return "computermouse.fill" }
        if n.contains("controller") { return "gamecontroller.fill" }
        return "dot.radiowaves.left.and.right"
    }
}
