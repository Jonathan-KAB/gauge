import AppKit
import SwiftUI

/// sRGB colour stored as a hex string so themes are easy to read, share and persist.
struct RGB: Codable, Equatable, Hashable {
    var hex: String

    init(_ hex: String) { self.hex = hex.uppercased() }

    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .gray
        self.hex = String(format: "%02X%02X%02X",
                          Int((c.redComponent * 255).rounded()),
                          Int((c.greenComponent * 255).rounded()),
                          Int((c.blueComponent * 255).rounded()))
    }

    init(h: Double, s: Double, b: Double) {
        let hue = (h.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
        self.init(NSColor(hue: hue, saturation: min(max(s, 0), 1), brightness: min(max(b, 0), 1), alpha: 1))
    }

    var nsColor: NSColor {
        let v = UInt32(hex, radix: 16) ?? 0x888888
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    /// Appearance-aware colour: adjusted for contrast against light or dark backgrounds.
    var color: Color { Color(nsColor: adaptiveNSColor) }

    var adaptiveNSColor: NSColor {
        let hex = self.hex
        return NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return RGB(hex).adjusted(forDark: dark)
        }
    }

    // MARK: Contrast adaptation
    //
    // Themes are picked for looks, not contrast: Graphite's near-whites vanish on a light panel and
    // deep colours vanish on a dark one. Colours that would be too faint are remapped *inverted*
    // within the legal range (the palest becomes the darkest), so distinct colours stay distinct.
    // Hue is preserved; only brightness (and saturation, if needed) changes.

    /// Max luminance that still reads (~3:1, WCAG's UI-component minimum) on light panels (~#EEEEEE).
    private static let lightMaxL = 0.25
    /// Min luminance that reads on dark panels (~#2B2B2B).
    private static let darkMinL = 0.17

    nonisolated(unsafe) private static var adjustCache: [String: NSColor] = [:]

    func adjusted(forDark dark: Bool) -> NSColor {
        let key = hex + (dark ? "d" : "l")
        if let c = Self.adjustCache[key] { return c }
        let base = nsColor
        let l = Self.luminance(base)
        var result = base
        if !dark && l > Self.lightMaxL {
            // Map [0.25, 1] → [0.25, 0.06], inverted.
            let target = Self.lightMaxL - (l - Self.lightMaxL) / (1 - Self.lightMaxL) * (Self.lightMaxL - 0.06)
            result = Self.withLuminance(base, target)
        } else if dark && l < Self.darkMinL {
            // Map [0, 0.17] → [0.42, 0.17], inverted.
            let target = Self.darkMinL + (Self.darkMinL - l) / Self.darkMinL * (0.42 - Self.darkMinL)
            result = Self.withLuminance(base, target)
        }
        Self.adjustCache[key] = result
        return result
    }

    static func luminance(_ c: NSColor) -> Double {
        guard let c = c.usingColorSpace(.sRGB) else { return 0.5 }
        func lin(_ v: CGFloat) -> Double {
            let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    /// Same hue, brightness (then saturation) binary-searched to hit a target luminance.
    private static func withLuminance(_ c: NSColor, _ target: Double) -> NSColor {
        let c = c.usingColorSpace(.sRGB) ?? c
        var h = c.hueComponent
        var s = c.saturationComponent
        // Darkened yellows turn olive; nudge them toward amber, which stays recognisably "warning".
        if target < luminance(c) && s > 0.3 && h > 0.11 && h < 0.2 {
            h = 0.09 + (h - 0.11) * 0.2
        }
        func make(_ b: CGFloat, _ s: CGFloat) -> NSColor { NSColor(hue: h, saturation: s, brightness: b, alpha: 1) }
        // Very saturated blues can't get bright enough at full brightness: desaturate first.
        if luminance(make(1, s)) < target {
            var lo: CGFloat = 0, hi = s
            for _ in 0..<20 { let mid = (lo + hi) / 2; if luminance(make(1, mid)) < target { hi = mid } else { lo = mid } }
            s = lo
            return make(1, s)
        }
        var lo: CGFloat = 0, hi: CGFloat = 1
        for _ in 0..<20 { let mid = (lo + hi) / 2; if luminance(make(mid, s)) < target { lo = mid } else { hi = mid } }
        return make((lo + hi) / 2, s)
    }
}

/// Every colour the UI uses, by role.
struct Theme: Codable, Equatable {
    var cpu, cpuSystem, gpu: RGB
    var memory, memoryWired, memoryCompressed: RGB
    var download, upload: RGB
    var sensors, fan: RGB
    var disk, diskRead, diskWrite: RGB
    var battery, devices, processes: RGB
    var good, warn, bad: RGB

    /// Builds a full theme from six base colours plus three status colours.
    init(base b: [RGB], good: RGB, warn: RGB, bad: RGB) {
        let c = (0..<6).map { b.isEmpty ? RGB("888888") : b[$0 % b.count] }
        cpu = c[0]; cpuSystem = c[3]; gpu = c[1]
        memory = c[0]; memoryWired = c[2]; memoryCompressed = c[1]
        download = c[0]; upload = c[2]
        sensors = c[2]; fan = c[4]
        disk = c[5]; diskRead = c[4]; diskWrite = c[3]
        battery = good; devices = c[4]; processes = c[3]
        self.good = good; self.warn = warn; self.bad = bad
    }

    /// Editable roles, for the custom theme editor.
    static let roles: [(String, WritableKeyPath<Theme, RGB>)] = [
        ("CPU", \.cpu), ("CPU system", \.cpuSystem), ("GPU", \.gpu),
        ("Memory (app)", \.memory), ("Memory (wired)", \.memoryWired), ("Memory (compressed)", \.memoryCompressed),
        ("Download", \.download), ("Upload", \.upload),
        ("Sensors", \.sensors), ("Fans", \.fan),
        ("Disk", \.disk), ("Disk read", \.diskRead), ("Disk write", \.diskWrite),
        ("Battery", \.battery), ("Devices", \.devices), ("Processes", \.processes),
        ("Normal", \.good), ("Warning", \.warn), ("Critical", \.bad),
    ]

    var swatch: [Color] { [cpu, gpu, memoryWired, cpuSystem, fan].map(\.color) }

    func level(_ fraction: Double) -> Color {
        fraction < 0.6 ? good.color : fraction < 0.85 ? warn.color : bad.color
    }
    func temperature(_ c: Double) -> Color {
        c < 60 ? good.color : c < 80 ? warn.color : bad.color
    }
}

// MARK: - Presets

struct ThemePreset: Identifiable {
    let id: String
    let name: String
    let theme: Theme
}

extension Theme {
    static let system: Theme = {
        var t = Theme(base: [RGB("0A84FF"), RGB("BF5AF2"), RGB("FF9F0A"), RGB("FF453A"), RGB("64D2FF"), RGB("98989D")],
                      good: RGB("32D74B"), warn: RGB("FF9F0A"), bad: RGB("FF453A"))
        t.memory = RGB("0A84FF"); t.sensors = RGB("FF9F0A"); t.diskRead = RGB("32D74B"); t.diskWrite = RGB("FF375F")
        t.processes = RGB("FF375F"); t.devices = RGB("64D2FF")
        return t
    }()

    static let presets: [ThemePreset] = [
        ThemePreset(id: "system", name: "System", theme: .system),
        ThemePreset(id: "ocean", name: "Ocean", theme: Theme(
            base: ["2EC4B6", "3A86FF", "8ECAE6", "5E60CE", "48CAE4", "90A4AE"].map(RGB.init),
            good: RGB("2EC4B6"), warn: RGB("FFB703"), bad: RGB("EF476F"))),
        ThemePreset(id: "sunset", name: "Sunset", theme: Theme(
            base: ["FF7B54", "FFB26B", "FFD56F", "D6457A", "F4A261", "A0816C"].map(RGB.init),
            good: RGB("9BC53D"), warn: RGB("FFB26B"), bad: RGB("E63946"))),
        ThemePreset(id: "forest", name: "Forest", theme: Theme(
            base: ["52B788", "95D5B2", "D4A373", "2D6A4F", "B7E4C7", "8D99AE"].map(RGB.init),
            good: RGB("52B788"), warn: RGB("E9C46A"), bad: RGB("E76F51"))),
        ThemePreset(id: "lavender", name: "Lavender", theme: Theme(
            base: ["B8A1FF", "E0AAFF", "9D8DF1", "FF8FAB", "C8B6FF", "A5A5C8"].map(RGB.init),
            good: RGB("9EE493"), warn: RGB("FFD670"), bad: RGB("FF6B8B"))),
        ThemePreset(id: "graphite", name: "Graphite", theme: Theme(
            base: ["E5E5EA", "AEAEB2", "8E8E93", "636366", "D1D1D6", "7C7C80"].map(RGB.init),
            good: RGB("D1D1D6"), warn: RGB("FFD60A"), bad: RGB("FF6961"))),
        ThemePreset(id: "neon", name: "Neon", theme: Theme(
            base: ["00F5D4", "F15BB5", "FEE440", "9B5DE5", "00BBF9", "B8B8D1"].map(RGB.init),
            good: RGB("00F5D4"), warn: RGB("FEE440"), bad: RGB("F15BB5"))),
    ]
}

// MARK: - Store

/// Current theme + appearance options. Views observe this so they redraw on change; the static
/// `Palette.current` lets non-view helpers read colours without plumbing.
@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    /// "system", a preset id, "wallpaper" or "custom".
    @Published var selection: String { didSet { UserDefaults.standard.set(selection, forKey: "theme.id"); apply() } }
    @Published var custom: Theme { didSet { save(custom, "theme.custom"); if selection == "custom" { apply() } } }
    @Published var coloredMenuBar: Bool { didSet { UserDefaults.standard.set(coloredMenuBar, forKey: "theme.menuBarColored") } }
    @Published var tintPanel: Bool { didSet { UserDefaults.standard.set(tintPanel, forKey: "theme.tintPanel") } }
    @Published private(set) var theme: Theme = .system
    @Published private(set) var wallpaperTheme: Theme?
    @Published private(set) var wallpaperStatus: String?

    private var wallpaperKey: String?

    private init() {
        let d = UserDefaults.standard
        selection = d.string(forKey: "theme.id") ?? "system"
        custom = Self.load("theme.custom") ?? .system
        coloredMenuBar = d.object(forKey: "theme.menuBarColored") as? Bool ?? true
        tintPanel = d.object(forKey: "theme.tintPanel") as? Bool ?? false
        apply()

        // No public "wallpaper changed" notification exists; Space switches and wake are the
        // usual moments it changes, and we also re-check whenever the panel opens.
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ThemeStore.shared.refreshWallpaperIfNeeded() }
            }
        }
    }

    func apply() {
        switch selection {
        case "custom":
            theme = custom
        case "wallpaper":
            refreshWallpaperIfNeeded(force: wallpaperTheme == nil)
            theme = wallpaperTheme ?? .system
        default:
            theme = Theme.presets.first { $0.id == selection }?.theme ?? .system
        }
        Palette.current = theme
        AppIcon.apply(theme, id: selection)
    }

    func refreshWallpaperIfNeeded(force: Bool = false) {
        guard selection == "wallpaper" || force else { return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            wallpaperStatus = "Couldn't find the current wallpaper."
            return
        }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = url.path + "|" + (modified?.description ?? "")
        guard force || key != wallpaperKey else { return }
        wallpaperKey = key
        wallpaperStatus = "Reading wallpaper…"

        // Off the main thread: decoding a large image takes a moment, and if the wallpaper lives in a
        // protected folder (Downloads, Desktop…) macOS shows a privacy prompt that blocks the read.
        DispatchQueue.global(qos: .userInitiated).async {
            let extracted = WallpaperPalette.theme(from: url)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = ThemeStore.shared
                    if let extracted {
                        store.wallpaperTheme = extracted
                        store.wallpaperStatus = "From “\(url.deletingPathExtension().lastPathComponent)”"
                    } else {
                        store.wallpaperKey = nil   // allow a retry (e.g. after granting folder access)
                        store.wallpaperStatus = "Couldn't read this wallpaper (dynamic/video wallpaper, or folder access was denied). Using System colours."
                    }
                    if store.selection == "wallpaper" {
                        store.theme = store.wallpaperTheme ?? .system
                        Palette.current = store.theme
                        AppIcon.apply(store.theme, id: "wallpaper")
                    }
                }
            }
        }
    }

    /// Copies whatever is showing now into the custom slot so it can be tweaked.
    func customizeCurrent() {
        custom = theme
        selection = "custom"
    }

    private func save(_ t: Theme, _ key: String) {
        if let data = try? JSONEncoder().encode(t) { UserDefaults.standard.set(data, forKey: key) }
    }
    private static func load(_ key: String) -> Theme? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Theme.self, from: data)
    }
}

/// Synchronous read access for colour helpers called while a view body is evaluated.
enum Palette {
    nonisolated(unsafe) static var current: Theme = .system
}

// MARK: - Wallpaper palette extraction

enum WallpaperPalette {
    private struct HSB { var h, s, b: Double }

    static func theme(from url: URL) -> Theme? {
        guard let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let pixels = sample(cg, size: 64)
        guard !pixels.isEmpty else { return nil }
        return build(from: pixels)
    }

    /// Downscales the image and returns every pixel as HSB.
    private static func sample(_ image: CGImage, size: Int) -> [HSB] {
        var data = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(data: &data, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        var out: [HSB] = []
        out.reserveCapacity(size * size)
        for i in stride(from: 0, to: data.count, by: 4) {
            let c = NSColor(srgbRed: CGFloat(data[i]) / 255, green: CGFloat(data[i + 1]) / 255,
                            blue: CGFloat(data[i + 2]) / 255, alpha: 1)
            out.append(HSB(h: c.hueComponent, s: c.saturationComponent, b: c.brightnessComponent))
        }
        return out
    }

    private static func build(from px: [HSB]) -> Theme {
        // Hue histogram weighted by how "colourful" each pixel is.
        let bins = 24
        var weight = [Double](repeating: 0, count: bins)
        var members = [[HSB]](repeating: [], count: bins)
        var colourful = 0
        for p in px where p.b > 0.2 && p.s > 0.12 {
            let bin = min(Int(p.h * Double(bins)), bins - 1)
            weight[bin] += p.s * p.b
            members[bin].append(p)
            if p.s > 0.25 && p.b > 0.3 { colourful += 1 }
        }

        let warn = RGB(h: 40 / 360, s: 0.65, b: 1)
        let bad = RGB(h: 355 / 360, s: 0.6, b: 1)

        // Mostly black/white/grey wallpaper: build a soft monochrome palette around its faint tint.
        if Double(colourful) / Double(px.count) < 0.03 {
            let tinted = px.filter { $0.s > 0.04 && $0.b > 0.3 }
            let hue = circularMeanHue(tinted.isEmpty ? px : tinted)
            let sat = tinted.isEmpty ? 0 : min(tinted.map(\.s).reduce(0, +) / Double(tinted.count) * 2.5, 0.4)
            let base = [
                RGB(h: hue, s: max(sat, 0.18) + 0.12, b: 0.98),
                RGB(h: hue + 0.06, s: max(sat, 0.15) + 0.05, b: 0.88),
                RGB(h: hue - 0.06, s: max(sat, 0.12), b: 0.95),
                RGB(h: hue + 0.12, s: max(sat, 0.2) + 0.15, b: 0.80),
                RGB(h: hue, s: 0.06, b: 0.97),
                RGB(h: hue, s: 0.08, b: 0.68),
            ]
            return Theme(base: base, good: base[0], warn: warn, bad: bad)
        }

        // Colourful wallpaper: take the strongest hue peaks, at least 3 bins (45°) apart.
        let order = weight.indices.sorted { weight[$0] > weight[$1] }
        var picked: [Int] = []
        for bin in order where weight[bin] > 0 && picked.count < 6 {
            if picked.allSatisfy({ circularDistance($0, bin, bins) >= 3 }) { picked.append(bin) }
        }
        var base: [RGB] = picked.map { bin in
            let m = members[bin]
            let s = m.map(\.s).reduce(0, +) / Double(m.count)
            let b = m.map(\.b).reduce(0, +) / Double(m.count)
            // Clamp into a range that stays legible on both light and dark backgrounds.
            return RGB(h: circularMeanHue(m), s: min(max(s, 0.45), 0.85), b: min(max(b, 0.78), 1))
        }
        // Too few distinct hues: fill with analogous variations of the strongest one.
        let anchor = picked.first.map { circularMeanHue(members[$0]) } ?? 0.6
        var k = 1
        while base.count < 6 {
            let shift = Double((k + 1) / 2) * (k.isMultiple(of: 2) ? -0.07 : 0.07)
            base.append(RGB(h: anchor + shift, s: 0.5 + 0.08 * Double(k % 3), b: 0.95 - 0.06 * Double(k % 3)))
            k += 1
        }
        return Theme(base: base, good: base[0], warn: warn, bad: bad)
    }

    private static func circularMeanHue(_ px: [HSB]) -> Double {
        guard !px.isEmpty else { return 0.7 }
        var x = 0.0, y = 0.0
        for p in px {
            let a = p.h * 2 * .pi
            x += cos(a) * max(p.s, 0.01); y += sin(a) * max(p.s, 0.01)
        }
        let angle = atan2(y, x) / (2 * .pi)
        return angle < 0 ? angle + 1 : angle
    }

    private static func circularDistance(_ a: Int, _ b: Int, _ n: Int) -> Int {
        let d = abs(a - b)
        return min(d, n - d)
    }
}

// MARK: - Role colours used throughout the views

extension Color {
    static var cpu: Color { Palette.current.cpu.color }
    static var cpuSystem: Color { Palette.current.cpuSystem.color }
    static var gpu: Color { Palette.current.gpu.color }
    static var memoryApp: Color { Palette.current.memory.color }
    static var memoryWired: Color { Palette.current.memoryWired.color }
    static var memoryCompressed: Color { Palette.current.memoryCompressed.color }
    static var download: Color { Palette.current.download.color }
    static var upload: Color { Palette.current.upload.color }
    static var sensors: Color { Palette.current.sensors.color }
    static var fan: Color { Palette.current.fan.color }
    static var disk: Color { Palette.current.disk.color }
    static var diskRead: Color { Palette.current.diskRead.color }
    static var diskWrite: Color { Palette.current.diskWrite.color }
    static var battery: Color { Palette.current.battery.color }
    static var devices: Color { Palette.current.devices.color }
    static var processes: Color { Palette.current.processes.color }
    static var good: Color { Palette.current.good.color }
    static var warn: Color { Palette.current.warn.color }
    static var bad: Color { Palette.current.bad.color }

    static func load(_ fraction: Double) -> Color { Palette.current.level(fraction) }
    static func temperature(_ c: Double) -> Color { Palette.current.temperature(c) }
}
