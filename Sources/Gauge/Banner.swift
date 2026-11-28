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
