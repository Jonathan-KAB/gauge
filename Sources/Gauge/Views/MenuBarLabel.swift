import AppKit
import Combine
import SwiftUI

// MARK: - Status bar readout

enum BarStyle: String, CaseIterable, Identifiable {
    case bars, barsAndValues, values
    var id: String { rawValue }
    var label: String {
        switch self {
        case .bars: "Bars"
        case .barsAndValues: "Bars + values"
        case .values: "Values"
        }
    }
}

/// Numbers shown in the menu bar. Kept separate from Monitor so they can be tweened between samples.
struct BarValues {
    var cores: [Double] = []
    var cpuUser = 0.0, cpuSystem = 0.0
    var gpu: Double?
    var memApp = 0.0, memWired = 0.0, memCompressed = 0.0
    var temp: Double?
    var fanRPM: Double?, fanFraction = 0.0
    var upRate = 0.0, downRate = 0.0
    var batteryPresent = false, batteryCharge = 0.0, charging = false

    var cpuTotal: Double { cpuUser + cpuSystem }
    var memUsed: Double { memApp + memWired + memCompressed }

    @MainActor
    init(_ m: Monitor) {
        cores = m.cpu.perCore
        cpuUser = m.cpu.user; cpuSystem = m.cpu.system
        gpu = m.gpu.utilization
        let total = Double(max(m.memory.total, 1))
        memApp = Double(m.memory.app) / total
        memWired = Double(m.memory.wired) / total
        memCompressed = Double(m.memory.compressed) / total
        temp = m.sensors.cpuTemp
        if let fan = m.sensors.fans.max(by: { $0.rpm < $1.rpm }) {
            fanRPM = fan.rpm
            fanFraction = fan.maxRPM > 0 ? fan.rpm / fan.maxRPM : 0
        }
        upRate = m.network.upPerSec; downRate = m.network.downPerSec
        batteryPresent = m.battery.present; batteryCharge = m.battery.charge; charging = m.battery.isCharging
    }

    init() {}

    /// Largest visible bar change between two snapshots (0...1), used to skip pointless tweens.
    func maxDelta(to b: BarValues) -> Double {
        func net(_ r: Double) -> Double { r < 1 ? 0 : min(log10(r) / 9, 1) }
        var d = [abs(cpuUser - b.cpuUser), abs(cpuSystem - b.cpuSystem),
                 abs(memUsed - b.memUsed), abs((gpu ?? 0) - (b.gpu ?? 0)),
                 abs((temp ?? 0) - (b.temp ?? 0)) / 70, abs(fanFraction - b.fanFraction),
                 abs(net(upRate) - net(b.upRate)), abs(net(downRate) - net(b.downRate))]
        if cores.count == b.cores.count { d += zip(cores, b.cores).map { abs($0 - $1) } }
        return d.max() ?? 0
    }

    /// Interpolates every animatable number; discrete fields snap to the target.
    func lerp(to b: BarValues, _ t: Double) -> BarValues {
        func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        func lo(_ x: Double?, _ y: Double?) -> Double? { guard let y else { return nil }; return l(x ?? y, y) }
        var r = b
        if cores.count == b.cores.count { r.cores = zip(cores, b.cores).map { l($0, $1) } }
        r.cpuUser = l(cpuUser, b.cpuUser); r.cpuSystem = l(cpuSystem, b.cpuSystem)
        r.gpu = lo(gpu, b.gpu)
        r.memApp = l(memApp, b.memApp); r.memWired = l(memWired, b.memWired); r.memCompressed = l(memCompressed, b.memCompressed)
        r.temp = lo(temp, b.temp)
        r.fanRPM = lo(fanRPM, b.fanRPM); r.fanFraction = l(fanFraction, b.fanFraction)
        // Network rates span orders of magnitude, so tween in log space.
        r.upRate = pow(10, l(log10(max(upRate, 1)), log10(max(b.upRate, 1)))) - (b.upRate < 1 && t >= 1 ? 1 : 0)
        r.downRate = pow(10, l(log10(max(downRate, 1)), log10(max(b.downRate, 1)))) - (b.downRate < 1 && t >= 1 ? 1 : 0)
        r.batteryCharge = l(batteryCharge, b.batteryCharge)
        return r
    }
}

func batterySymbol(charge: Double, charging: Bool) -> String {
    if charging { return "battery.100percent.bolt" }
    switch charge {
    case 0.875...: return "battery.100percent"
    case 0.625...: return "battery.75percent"
    case 0.375...: return "battery.50percent"
    case 0.125...: return "battery.25percent"
    default: return "battery.0percent"
    }
}

// MARK: - Status item + popover

/// Gate so the (chart-heavy) popover view tree only exists — and only observes the monitor — while open.
@MainActor
final class PopoverGate: ObservableObject {
    @Published var isOpen = false
}

private struct PopoverRoot: View {
    @ObservedObject var gate: PopoverGate
    let monitor: Monitor

    var body: some View {
        if gate.isOpen {
            PopoverView().environmentObject(monitor)
        } else {
            Color.clear.frame(width: 340, height: 1)
        }
    }
}

@MainActor
final class StatusController: NSObject, NSPopoverDelegate {
    static let shared = StatusController()

    private var item: NSStatusItem?
    let popover = NSPopover()
    private let gate = PopoverGate()
    private var monitor: Monitor?

    // Tweening state. Frames are rendered to a plain image: macOS re-snapshots status items (for
    // every display/Space) on each change, so a live SwiftUI view animating at 120 Hz costs ~20% CPU.
    // A Core Graphics image at ~10 fps for 0.4 s after each sample is nearly free.
    private var shown = BarValues()
    private var from = BarValues()
    private var target = BarValues()
    private var animStart = Date()
    private var animTimer: Timer?
    private var observers: [Any] = []
    private var appearanceObservation: NSKeyValueObservation?
    private var settingsSignature = ""
    private static let animDuration = 0.4
    private static let fps = 10.0

    func install(monitor: Monitor) {
        guard item == nil else { return }
        self.monitor = monitor
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        guard let button = item.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(toggle)

        let host = NSHostingController(rootView: PopoverRoot(gate: gate, monitor: monitor))
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        target = BarValues(monitor); shown = target
        monitor.onSample = { [weak self] in self?.monitorDidSample() }

        // Redraw when settings/theme change or the menu bar flips light/dark (it follows the wallpaper).
        // Note: AppKit itself writes to defaults when a status item changes (it saves the item's
        // position), so react only when one of *our* menu bar settings actually changed, otherwise
        // render → defaults write → notification → render loops forever.
        settingsSignature = Self.currentSettingsSignature()
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let c = StatusController.shared
                    let sig = Self.currentSettingsSignature()
                    guard sig != c.settingsSignature else { return }
                    c.settingsSignature = sig
                    c.render()
                }
            })
        observers.append(ThemeStore.shared.objectWillChange.sink { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { StatusController.shared.render() } }
        })
        // Setting button.image itself re-fires this KVO, so only re-render on a real light/dark flip.
        appearanceObservation = button.observe(\.effectiveAppearance) { _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let c = StatusController.shared
                    if c.isDarkMenuBar != c.lastRenderedDark { c.render() }
                }
            }
        }
        render()
    }

    private static func currentSettingsSignature() -> String {
        let d = UserDefaults.standard
        return ["bar.cpu", "bar.memory", "bar.gpu", "bar.temp", "bar.fan", "bar.network", "bar.battery",
                "bar.style", "bar.cpuPerCore", "bar.animate"]
            .map { "\($0)=\(d.object(forKey: $0).map { "\($0)" } ?? "-")" }
            .joined(separator: ";")
    }

    private func monitorDidSample() {
        guard let monitor else { return }
        from = shown
        target = BarValues(monitor)
        let animate = UserDefaults.standard.object(forKey: "bar.animate") as? Bool ?? true
        // Each frame makes macOS re-snapshot the status item, so only tween visible changes.
        guard animate, from.maxDelta(to: target) > 0.03 else { shown = target; render(); return }
        animStart = Date()
        if animTimer == nil {
            let t = Timer(timeInterval: 1 / Self.fps, repeats: true) { _ in
                MainActor.assumeIsolated { StatusController.shared.step() }
            }
            RunLoop.main.add(t, forMode: .common)
            animTimer = t
        }
        step()
    }

    private func step() {
        let t = min(Date().timeIntervalSince(animStart) / Self.animDuration, 1)
        let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
        shown = from.lerp(to: target, eased)
        render()
        if t >= 1 { animTimer?.invalidate(); animTimer = nil }
    }

    nonisolated(unsafe) static var renderCount = 0
    private var lastRenderedDark: Bool?
    private var isDarkMenuBar: Bool {
        item?.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    func render() {
        guard let button = item?.button else { return }
        let dark = isDarkMenuBar
        lastRenderedDark = dark
        let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let image = StatusBarRenderer.image(shown, .current(dark: dark, colored: ThemeStore.shared.coloredMenuBar),
                                            scale: scale)
        button.image = image
        // Changing the length relayouts the whole status bar, so only touch it when it really changes.
        if item?.length != image.size.width { item?.length = image.size.width }
        if ProcessInfo.processInfo.environment["GAUGE_DEBUG_RENDER"] != nil { Self.renderCount += 1 }
    }

    func togglePopover() { toggle() }

    @objc private func toggle() {
        guard let button = item?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            gate.isOpen = true
            monitor?.detailed = true
            if let view = popover.contentViewController?.view {
                view.layoutSubtreeIfNeeded()
                let size = view.fittingSize
                // The gated content may not have laid out yet on the first open; fall back to its known height.
                popover.contentSize = NSSize(width: 340, height: size.height > 300 ? size.height : 688)
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            button.highlight(true)
        }
    }

    func closePopover() { popover.performClose(nil) }

    func popoverDidClose(_ notification: Notification) {
        item?.button?.highlight(false)
        gate.isOpen = false
        monitor?.detailed = false
    }
}

// MARK: - App icon

/// Colours for the app icon. `classic` is the original design (used by the System theme and the
/// .icns in the bundle); other themes derive theirs from the theme palette.
struct IconPalette {
    var backgroundTop: Color
    var backgroundBottom: Color
    var glyphStart: Color
    var glyphEnd: Color

    static let classic = IconPalette(
        backgroundTop: Color(red: 0.16, green: 0.20, blue: 0.32),
        backgroundBottom: Color(red: 0.05, green: 0.06, blue: 0.10),
        glyphStart: Color(red: 0.35, green: 0.85, blue: 0.65),
        glyphEnd: Color(red: 0.25, green: 0.55, blue: 1.0))

    static func forTheme(_ t: Theme, id: String) -> IconPalette {
        guard id != "system" else { return .classic }
        // Background: a deep, low-saturation shade of the theme's main hue (neutral for greys).
        let base = t.cpu.nsColor.usingColorSpace(.sRGB) ?? .gray
        let hue = base.hueComponent, sat = base.saturationComponent
        func bg(_ b: CGFloat, _ satScale: CGFloat) -> Color {
            Color(nsColor: NSColor(hue: hue, saturation: min(sat, 0.6) * satScale, brightness: b, alpha: 1))
        }
        // Theme colours are designed for dark backgrounds, so use them unadjusted on the dark tile.
        return IconPalette(backgroundTop: bg(0.30, 0.55), backgroundBottom: bg(0.09, 0.45),
                           glyphStart: Color(nsColor: t.cpu.nsColor), glyphEnd: Color(nsColor: t.gpu.nsColor))
    }
}

/// The app icon, drawn in SwiftUI so the repo needs no binary design assets.
struct AppIconView: View {
    var palette: IconPalette = .classic

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .fill(LinearGradient(colors: [palette.backgroundTop, palette.backgroundBottom],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.system(size: 470, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: [palette.glyphStart, palette.glyphEnd],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .offset(y: 10)
        }
        .frame(width: 1024, height: 1024)
    }
}

/// Keeps the running app's icon (About pane, alerts, app switcher) in step with the theme.
@MainActor
enum AppIcon {
    private static var lastKey: String?

    static func apply(_ theme: Theme, id: String) {
        // Command-line modes (--dump, --snapshot…) run before NSApplication exists.
        guard let app = NSApp else { return }
        let key = id + (try? JSONEncoder().encode(theme)).map { $0.base64EncodedString() }.orEmpty
        guard key != lastKey else { return }
        lastKey = key
        let renderer = ImageRenderer(content: AppIconView(palette: .forTheme(theme, id: id)))
        renderer.scale = 0.5   // 512 px is plenty for every place the runtime icon appears
        if let image = renderer.nsImage { app.applicationIconImage = image }
    }
}

private extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}

@MainActor
enum IconExporter {
    /// `Gauge --iconset Dir.iconset` writes every size `iconutil` needs.
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--iconset"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = base * scale
                let renderer = ImageRenderer(content: AppIconView().scaleEffect(CGFloat(px) / 1024)
                    .frame(width: CGFloat(px), height: CGFloat(px)))
                renderer.scale = 1
                guard let cg = renderer.cgImage else { continue }
                let rep = NSBitmapImageRep(cgImage: cg)
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name))
            }
        }
        exit(0)
    }
}
