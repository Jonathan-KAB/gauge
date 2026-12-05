import AppKit

/// Draws the menu bar readout with Core Graphics. This runs for every animation frame, so it is
/// deliberately simple: measure items, then draw icons, bars and text into a vector NSImage.
enum StatusBarRenderer {
    struct Options {
        var showCPU = true, showGPU = false, showMemory = true, showTemp = true
        var showFan = false, showNetwork = false, showBattery = false
        var style: BarStyle = .bars
        var cpuPerCore = true
        var colored = true
        var dark = true

        static func current(dark: Bool, colored: Bool) -> Options {
            let d = UserDefaults.standard
            func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
            var o = Options()
            o.showCPU = bool("bar.cpu", true); o.showGPU = bool("bar.gpu", false)
            o.showMemory = bool("bar.memory", true); o.showTemp = bool("bar.temp", true)
            o.showFan = bool("bar.fan", false); o.showNetwork = bool("bar.network", false)
            o.showBattery = bool("bar.battery", false)
            o.style = BarStyle(rawValue: d.string(forKey: "bar.style") ?? "") ?? .bars
            o.cpuPerCore = bool("bar.cpuPerCore", true)
            o.colored = colored; o.dark = dark
            return o
        }
    }

    private enum Element {
        case icon(String)
        case bar([(Double, NSColor)], width: CGFloat)
        case text(String, placeholder: String)
        case stacked(String, String, placeholder: String)
        case gap(CGFloat)
    }

    private static let height: CGFloat = 22
    private static let barHeight: CGFloat = 14
    private static let iconFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)

    static func image(_ v: BarValues, _ o: Options, scale: CGFloat = 2) -> NSImage {
        let ink: NSColor = o.colored ? (o.dark ? .white : NSColor(white: 0.1, alpha: 1)) : .black
        let theme = Palette.current
        func tint(_ c: RGB, dim: Bool = false) -> NSColor {
            o.colored ? c.adjusted(forDark: o.dark) : ink.withAlphaComponent(dim ? 0.55 : 1)
        }
        func level(_ f: Double) -> RGB { f < 0.6 ? theme.good : f < 0.85 ? theme.warn : theme.bad }
        func temp(_ c: Double) -> RGB { c < 60 ? theme.good : c < 80 ? theme.warn : theme.bad }

        let bars = o.style != .values
        let values = o.style != .bars
        var groups: [[Element]] = []

        func item(_ symbol: String, _ value: String, placeholder: String = "100%", bar: [Element]) {
            var g: [Element] = [.icon(symbol)]
            if bars { g += [.gap(3)] + bar }
            if values { g += [.gap(3), .text(value, placeholder: placeholder)] }
            groups.append(g)
        }

        if o.showCPU {
            var bar: [Element] = []
            if o.cpuPerCore && !v.cores.isEmpty {
                for (i, c) in v.cores.enumerated() {
                    if i > 0 { bar.append(.gap(1)) }
                    bar.append(.bar([(c, tint(level(c)))], width: 2.5))
                }
            } else {
                bar = [.bar([(v.cpuUser, tint(theme.cpu)), (v.cpuSystem, tint(theme.cpuSystem, dim: true))], width: 4)]
            }
            item("cpu", Format.percent(v.cpuTotal), bar: bar)
        }
        if o.showGPU, let g = v.gpu {
            item("square.stack.3d.up.fill", Format.percent(g), bar: [.bar([(g, tint(theme.gpu))], width: 4)])
        }
        if o.showMemory {
            item("memorychip", Format.percent(v.memUsed), bar: [.bar([
                (v.memApp, tint(theme.memory)),
                (v.memWired, tint(theme.memoryWired, dim: true)),
                (v.memCompressed, tint(theme.memoryCompressed, dim: true)),
            ], width: 4)])
        }
        if o.showTemp, let t = v.temp {
            item("thermometer.medium", Format.temp(t), placeholder: "100°",
                 bar: [.bar([((t - 30) / 70, tint(temp(t)))], width: 4)])
        }
        if o.showFan, let rpm = v.fanRPM {
            item("fan.fill", Format.rpm(rpm), placeholder: "8888", bar: [.bar([(v.fanFraction, tint(theme.fan))], width: 4)])
        }
        if o.showNetwork {
            var g: [Element] = []
            if bars {
                g = [.bar([(logScale(v.upRate), tint(theme.upload))], width: 3.5), .gap(1.5),
                     .bar([(logScale(v.downRate), tint(theme.download))], width: 3.5)]
            } else {
                g = [.icon("network")]
            }
            if values {
                g += [.gap(3), .stacked("↑ " + Format.rate(v.upRate, short: true),
                                        "↓ " + Format.rate(v.downRate, short: true), placeholder: "↑ 888K")]
            }
            groups.append(g)
        }
        if o.showBattery, v.batteryPresent {
            groups.append([.icon(batterySymbol(charge: v.batteryCharge, charging: v.charging)), .gap(3),
                           .text(Format.percent(v.batteryCharge), placeholder: "100%")])
        }
        if groups.isEmpty { groups = [[.icon("gauge.with.dots.needle.67percent")]] }

        // Flatten with 8pt between groups. macOS already pads a status item inside its highlight
        // pill, so add almost nothing at the ends: 1pt on the right matches the ~1pt side bearing
        // every SF Symbol carries on its left, so the visible margins come out equal.
        var elements: [Element] = []
        for (i, g) in groups.enumerated() {
            if i > 0 { elements.append(.gap(8)) }
            elements += g
        }
        elements.append(.gap(1))

        let width = ceil(elements.reduce(0) { $0 + measure($1) })
        let size = NSSize(width: width, height: height)

        // Rasterise once into a bitmap. macOS redraws status items several times per update (one
        // snapshot per display/Space); blitting a bitmap is far cheaper than replaying vector drawing.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return NSImage(size: size)
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        var x: CGFloat = 0
        for e in elements {
            draw(e, at: x, ink: ink)
            x += measure(e)
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = !o.colored
        return image
    }

    // MARK: Layout + drawing

    private static var symbolCache: [String: NSImage] = [:]
    private static var widthCache: [String: CGFloat] = [:]

    private static func symbol(_ name: String) -> NSImage? {
        if let s = symbolCache[name] { return s }
        let s = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        symbolCache[name] = s
        return s
    }

    private static func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
        let key = "\(font.pointSize)|\(s)"
        if let w = widthCache[key] { return w }
        let w = ceil((s as NSString).size(withAttributes: [.font: font]).width)
        widthCache[key] = w
        return w
    }

    private static func measure(_ e: Element) -> CGFloat {
        switch e {
        case .icon(let name): return symbol(name)?.size.width ?? 14
        case .bar(_, let w): return w
        case .text(_, let p): return textWidth(p, valueFont)
        case .stacked(_, _, let p): return textWidth(p, smallFont)
        case .gap(let g): return g
        }
    }

    private static func draw(_ e: Element, at x: CGFloat, ink: NSColor) {
        switch e {
        case .icon(let name):
            guard let img = symbol(name) else { return }
            let rect = NSRect(x: x, y: (height - img.size.height) / 2, width: img.size.width, height: img.size.height)
            // Tint the template symbol: draw it, then fill with the ink colour using its alpha as a mask.
            NSGraphicsContext.current?.saveGraphicsState()
            img.draw(in: rect)
            ink.set()
            rect.fill(using: .sourceAtop)
            NSGraphicsContext.current?.restoreGraphicsState()

        case .bar(let segments, let w):
            let y0 = (height - barHeight) / 2
            let track = NSBezierPath(roundedRect: NSRect(x: x, y: y0, width: w, height: barHeight), xRadius: 1, yRadius: 1)
            ink.withAlphaComponent(0.18).setFill()
            track.fill()
            NSGraphicsContext.current?.saveGraphicsState()
            track.addClip()
            var y = y0
            for (f, color) in segments {
                let h = barHeight * CGFloat(min(max(f, 0), 1))
                color.setFill()
                NSRect(x: x, y: y, width: w, height: h).fill()
                y += h
            }
            NSGraphicsContext.current?.restoreGraphicsState()

        case .text(let s, let p):
            let attrs: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: ink]
            let w = textWidth(p, valueFont), tw = textWidth(s, valueFont)
            let size = (s as NSString).size(withAttributes: attrs)
            (s as NSString).draw(at: NSPoint(x: x + w - tw, y: (height - size.height) / 2), withAttributes: attrs)

        case .stacked(let top, let bottom, let p):
            let attrs: [NSAttributedString.Key: Any] = [.font: smallFont, .foregroundColor: ink]
            let w = textWidth(p, smallFont)
            let lineH = smallFont.ascender - smallFont.descender
            for (i, s) in [top, bottom].enumerated() {
                let tw = textWidth(s, smallFont)
                let y = height / 2 + (i == 0 ? -1 : -lineH + 1.5)
                (s as NSString).draw(at: NSPoint(x: x + w - tw, y: y), withAttributes: attrs)
            }

        case .gap:
            break
        }
    }

    /// 1 B/s → 0, 1 KB/s → 0.33, 1 MB/s → 0.67, 1 GB/s → 1. Keeps small traffic visible.
    private static func logScale(_ bytesPerSec: Double) -> Double {
        bytesPerSec < 1 ? 0 : min(log10(bytesPerSec) / 9, 1)
    }
}
