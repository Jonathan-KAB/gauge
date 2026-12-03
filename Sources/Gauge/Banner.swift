import AppKit
import SwiftUI

/// `Gauge --banner out.png` renders the README banner (1280×640, also GitHub's social-preview size)
/// from the app's real views and live readings, so the repo needs no hand-made marketing assets.
///
/// Uses whatever theme is selected; pass `-theme.id system` to render the default look without
/// changing your saved settings (command-line arguments override UserDefaults for that run).
@MainActor
enum Banner {
    static let size = CGSize(width: 1280, height: 640)

    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--banner"), i + 1 < args.count else { return }
        let store = ThemeStore.shared
        PopoverView.machineNameOverride = "MacBook Pro"   // never publish the real computer name
        let monitor = Monitor()
        monitor.detailed = true
        for _ in 0..<95 { Thread.sleep(forTimeInterval: 0.1); monitor.sample() }
        Thread.sleep(forTimeInterval: 0.5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        var o = StatusBarRenderer.Options.current(dark: true, colored: true)
        o.style = .bars; o.showCPU = true; o.showMemory = true; o.showTemp = true
        o.showGPU = true; o.showNetwork = true
        let meters = StatusBarRenderer.image(BarValues(monitor), o, scale: 2)

        let view = BannerView(theme: store.theme, icon: .forTheme(store.theme, id: store.selection),
                              meters: meters, monitor: monitor)
        let renderer = ImageRenderer(content: ScrollViewFlattener { view })
        renderer.scale = 2
        // ImageRenderer hands back a deep-colour image; flatten to 8-bit sRGB so the PNG stays small.
        if let cg = renderer.cgImage,
           let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            if let flat = ctx.makeImage() {
                try? NSBitmapImageRep(cgImage: flat).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: args[i + 1]))
            }
        }
        exit(0)
    }
}

private struct BannerView: View {
    let theme: Theme
    let icon: IconPalette
    let meters: NSImage
    let monitor: Monitor

    var body: some View {
        ZStack(alignment: .topLeading) {
            background

            // Left: identity, tagline, a faux menu bar with the real meters, feature chips.
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 22) {
                    AppIconView(palette: icon).scaleEffect(128.0 / 1024).frame(width: 128, height: 128)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Gauge").font(.system(size: 72, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("for macOS").font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                Text("A free, open-source system monitor\nthat lives in your menu bar.")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineSpacing(4)
                    .padding(.top, 34)

                menuBar.padding(.top, 34)

                chips.padding(.top, 26)
            }
            .padding(.leading, 76)
            .frame(height: Banner.size.height)   // centre the column vertically

            // Right: the real panel, bleeding off the bottom edge.
            PopoverView().environmentObject(monitor)
                .environment(\.colorScheme, .dark)
                .background(.black.opacity(0.35))
                .background(Color(white: 0.13))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 1))
                .shadow(color: .black.opacity(0.55), radius: 40, y: 18)
                .frame(width: 340, alignment: .top)
                .fixedSize()
                .offset(x: 852, y: 62)
        }
        .frame(width: Banner.size.width, height: Banner.size.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.13), Color(red: 0.03, green: 0.035, blue: 0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(nsColor: theme.cpu.nsColor).opacity(0.30), .clear],
                           center: UnitPoint(x: 0.08, y: 0.0), startRadius: 0, endRadius: 620)
            RadialGradient(colors: [Color(nsColor: theme.gpu.nsColor).opacity(0.28), .clear],
                           center: UnitPoint(x: 0.82, y: 0.55), startRadius: 0, endRadius: 560)
            // Faint grid, like graph paper behind a chart.
            Canvas { ctx, size in
                var p = Path()
                stride(from: 0, through: size.width, by: 40).forEach { x in
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                }
                stride(from: 0, through: size.height, by: 40).forEach { y in
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                }
                ctx.stroke(p, with: .color(.white.opacity(0.035)), lineWidth: 1)
            }
        }
    }

    /// A slice of a dark menu bar showing the actual rendered meters at 1.5×.
    private var menuBar: some View {
        HStack(spacing: 16) {
            Image(systemName: "wifi").font(.system(size: 17, weight: .medium))
            Image(nsImage: meters).resizable().interpolation(.high)
                .frame(width: meters.size.width * 1.5, height: meters.size.height * 1.5)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.16)))
            Image(systemName: "battery.75percent").font(.system(size: 19, weight: .regular))
            Text("Fri 9:41").font(.system(size: 17, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 18)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
    }

    private var chips: some View {
        let items: [(String, String, RGB)] = [
            ("cpu", "CPU", theme.cpu), ("square.stack.3d.up.fill", "GPU", theme.gpu),
            ("memorychip", "Memory", theme.memory), ("thermometer.medium", "Sensors", theme.sensors),
            ("fan.fill", "Fans", theme.fan), ("network", "Network", theme.download),
        ]
        return HStack(spacing: 10) {
            ForEach(items.indices, id: \.self) { n in
                HStack(spacing: 7) {
                    Image(systemName: items[n].0).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: items[n].2.nsColor))
                    Text(items[n].1).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 13).frame(height: 34)
                .background(Capsule().fill(.white.opacity(0.07)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
            }
        }
    }
}

// MARK: - Art QR code

/// `Gauge --qr out.png [url]` renders a scannable QR code drawn in Gauge's own style: each column
/// of modules becomes a meter bar, the finder patterns become rings, and the app icon sits in the
/// middle. Uses the highest error-correction level so the icon and rounding don't stop it scanning.
@MainActor
enum ArtQR {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--qr"), i + 1 < args.count else { return }
        let url = (i + 2 < args.count && !args[i + 2].hasPrefix("-")) ? args[i + 2]
            : "https://github.com/\(UpdateChecker.repository)/releases/latest"
        guard let matrix = QRMatrix(url) else { print("couldn't encode"); exit(1) }
        let store = ThemeStore.shared
        let view = ArtQRView(m: matrix, theme: store.theme, icon: .forTheme(store.theme, id: store.selection))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let cg = renderer.cgImage, let flat = flatten(cg) else { exit(1) }
        let out = URL(fileURLWithPath: args[i + 1])
        try? NSBitmapImageRep(cgImage: flat).representation(using: .png, properties: [:])?.write(to: out)
        // Prove it scans.
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let found = detector?.features(in: CIImage(cgImage: flat)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        print("modules: \(matrix.n)×\(matrix.n)  decodes to: \(found?.first ?? "NOTHING")")
        exit(found?.first == url ? 0 : 2)
    }

    static func flatten(_ cg: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx.makeImage()
    }
}

/// The module grid from Core Image's generator, quiet zone trimmed.
struct QRMatrix {
    let n: Int
    private let bits: [Bool]
    func dark(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < n && y < n && bits[y * n + x] }

    init?(_ text: String) {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        f.setValue("H", forKey: "inputCorrectionLevel")
        guard let img = f.outputImage,
              let cg = CIContext().createCGImage(img, from: img.extent) else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Rows come out top-first in memory for a bitmap context, matching QR orientation.
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where px[y * w + x] < 128 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxX - minX == maxY - minY else { return nil }
        n = maxX - minX + 1
        var b = [Bool](repeating: false, count: n * n)
        for y in 0..<n { for x in 0..<n { b[y * n + x] = px[(y + minY) * w + (x + minX)] < 128 } }
        bits = b
    }
}

private struct ArtQRView: View {
    let m: QRMatrix
    let theme: Theme
    let icon: IconPalette

    private let canvas: CGFloat = 1024
    private var cell: CGFloat { 820 / CGFloat(m.n + 2) }   // one-module margin inside the card

    /// Finder patterns occupy the 7×7 corners; the icon clears a square in the middle.
    private func isFinder(_ x: Int, _ y: Int) -> Bool {
        (x < 7 && y < 7) || (x >= m.n - 7 && y < 7) || (x < 7 && y >= m.n - 7)
    }
    private var iconModules: Int { m.n >= 33 ? 9 : 7 }
    private func isIcon(_ x: Int, _ y: Int) -> Bool {
        let lo = (m.n - iconModules) / 2, hi = lo + iconModules
        return x >= lo && x < hi && y >= lo && y < hi
    }

    /// A diagonal sweep through the theme (CPU → GPU → sensors), blended by hue so it never goes muddy.
    private func colour(_ x: Int, _ y: Int) -> Color {
        let stops = [theme.cpu, theme.gpu, theme.sensors].map {
            ($0.adjusted(forDark: false).usingColorSpace(.sRGB) ?? .gray)
        }
        let t = CGFloat(x + y) / CGFloat(max(2 * (m.n - 1), 1)) * CGFloat(stops.count - 1)
        let a = stops[min(Int(t), stops.count - 1)], b = stops[min(Int(t) + 1, stops.count - 1)]
        let f = t - floor(t)
        var dh = b.hueComponent - a.hueComponent
        if dh > 0.5 { dh -= 1 } else if dh < -0.5 { dh += 1 }
        var h = a.hueComponent + dh * f
        if h < 0 { h += 1 } else if h > 1 { h -= 1 }
        return Color(nsColor: NSColor(hue: h,
                                      saturation: a.saturationComponent + (b.saturationComponent - a.saturationComponent) * f,
                                      brightness: a.brightnessComponent + (b.brightnessComponent - a.brightnessComponent) * f,
                                      alpha: 1))
    }

    var body: some View {
        ZStack {
            // Paper: warm off-white with soft theme-coloured light.
            Color(red: 0.965, green: 0.96, blue: 0.945)
            RadialGradient(colors: [Color(nsColor: theme.cpu.nsColor).opacity(0.22), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 700)
            RadialGradient(colors: [Color(nsColor: theme.gpu.nsColor).opacity(0.18), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 700)

            // Card holding the code.
            RoundedRectangle(cornerRadius: 56, style: .continuous)
                .fill(.white)
                .frame(width: 880, height: 880)
                .shadow(color: .black.opacity(0.10), radius: 30, y: 14)
                .shadow(color: .black.opacity(0.06), radius: 2, y: 1)

            Canvas { ctx, _ in
                let s = cell
                let origin = CGPoint(x: (canvas - CGFloat(m.n) * s) / 2, y: (canvas - CGFloat(m.n) * s) / 2 - 18)
                func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect {
                    CGRect(x: origin.x + CGFloat(x) * s, y: origin.y + CGFloat(y) * s,
                           width: CGFloat(w) * s, height: CGFloat(h) * s)
                }
                // Data: merge vertical runs into meter bars.
                for x in 0..<m.n {
                    var y = 0
                    while y < m.n {
                        guard m.dark(x, y), !isFinder(x, y), !isIcon(x, y) else { y += 1; continue }
                        var end = y
                        while end + 1 < m.n, m.dark(x, end + 1), !isFinder(x, end + 1), !isIcon(x, end + 1) { end += 1 }
                        let r = rect(x, y, 1, end - y + 1).insetBy(dx: s * 0.1, dy: s * 0.06)
                        ctx.fill(Path(roundedRect: r, cornerRadius: s * 0.32, style: .continuous),
                                 with: .color(colour(x, (y + end) / 2)))
                        y = end + 1
                    }
                }
                // Finder patterns: a ring and a dot, like the panel's gauges.
                for (fx, fy) in [(0, 0), (m.n - 7, 0), (0, m.n - 7)] {
                    let outer = rect(fx, fy, 7, 7)
                    let ring = Path(ellipseIn: outer.insetBy(dx: s * 0.5, dy: s * 0.5))
                    let ink = colour(fx + 3, fy + 3)
                    ctx.stroke(ring, with: .color(ink), lineWidth: s * 0.98)
                    ctx.fill(Path(ellipseIn: rect(fx + 2, fy + 2, 3, 3).insetBy(dx: -s * 0.1, dy: -s * 0.1)),
                             with: .color(ink))
                }
            }
            .frame(width: canvas, height: canvas)

            // Centre: the app icon.
            AppIconView(palette: icon)
                .scaleEffect(cell * CGFloat(iconModules) * 1.12 / 1024)
                .frame(width: cell * CGFloat(iconModules), height: cell * CGFloat(iconModules))
                .offset(y: -18)

            // Caption.
            HStack(spacing: 10) {
                Text("Gauge").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("free system monitor for macOS").font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.black.opacity(0.45))
            }
            .foregroundStyle(.black.opacity(0.82))
            .offset(y: 418)
        }
        .frame(width: canvas, height: canvas)
        .environment(\.colorScheme, .light)
    }
}
