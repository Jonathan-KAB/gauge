import AppKit
import Charts
import SwiftUI

// MARK: - Monterey / Control Center building blocks

/// Circular colour badge holding a glyph, as in Control Center's module headers.
struct IconBadge: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 26
    @Environment(\.self) private var environment

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint.isLight(in: environment) ? Color.black.opacity(0.75) : .white)
            .frame(width: size, height: size)
            .background(Circle().fill(tint.gradient).shadow(color: .black.opacity(0.2), radius: 2, y: 1))
    }
}

/// A translucent rounded module: badge, title + subtitle, optional headline value, then content.
struct Module<Content: View>: View {
    let title: String
    let symbol: String
    var tint: Color = .accentColor
    var subtitle: String? = nil
    var value: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                IconBadge(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let value {
                    Text(value)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            content
        }
        .padding(12)
        .moduleBackground()
    }
}

extension View {
    /// Control Center-style module surface: a light translucent material with a hairline edge.
    func moduleBackground(cornerRadius: CGFloat = 12) -> some View {
        modifier(RaisedSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }
}

/// A surface that sits *above* the panel: a lighter, denser fill than the popover behind it, a soft
/// drop shadow, and a faint highlight along the top edge, so modules read as raised tiles.
struct RaisedSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                shape
                    .fill(dark ? Color.white.opacity(0.10) : Color.white.opacity(0.62))
                    .background(.regularMaterial, in: shape)
                    .shadow(color: .black.opacity(dark ? 0.35 : 0.14), radius: 7, x: 0, y: 3)
                    .shadow(color: .black.opacity(dark ? 0.25 : 0.08), radius: 1, x: 0, y: 0.5)
            }
            .overlay {
                // Top-lit hairline: bright at the top, fading out, like a raised edge catching light.
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(dark ? 0.22 : 0.8), .white.opacity(dark ? 0.04 : 0.15)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
            }
    }
}

/// One small stat: value over a caption, optionally with a coloured dot.
struct Tile: View {
    let label: String
    let value: String
    var color: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(spacing: 4) {
                if let color { Circle().fill(color).frame(width: 6, height: 6) }
                Text(label).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Evenly spaced row(s) of tiles.
struct Tiles: View {
    let items: [Tile]
    var columns = 3

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + columns, items.count), id: \.self) { i in items[i] }
                    if items.count - start < columns {
                        ForEach(0..<(columns - (items.count - start)), id: \.self) { _ in Color.clear.frame(height: 1) }
                    }
                }
            }
        }
    }
}

/// Ring gauge with the value in the middle, like Monterey's Batteries widget.
struct Ring: View {
    let fraction: Double
    let tint: Color
    let label: String
    let value: String
    var symbol: String? = nil
    var size: CGFloat = 50

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: min(max(fraction, 0.001), 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: fraction)
                VStack(spacing: 0) {
                    if let symbol {
                        Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    Text(value)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                }
                .padding(6)
            }
            .frame(width: size, height: size)
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Round translucent icon button for header actions (Control Center style).
struct CircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .modifier(RaisedSurface(shape: Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct Bar: View {
    let fraction: Double
    var tint: Color = .accentColor
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(tint).frame(width: max(geo.size.width * min(max(fraction, 0), 1), fraction > 0 ? height : 0))
            }
        }
        .frame(height: height)
    }
}

/// Horizontal bar split into coloured segments (fractions of the whole).
struct SegmentedBar: View {
    let segments: [(Double, Color)]
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(segments.indices, id: \.self) { i in
                    Rectangle().fill(segments[i].1)
                        .frame(width: max(geo.size.width * segments[i].0 - 1, 0))
                }
                Spacer(minLength: 0)
            }
            .background(.quaternary)
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

struct Sparkline: View {
    let history: History
    var tint: Color = .accentColor
    var upperBound: Double? = 1
    var height: CGFloat = 36

    var body: some View {
        Chart(history.samples) { s in
            AreaMark(x: .value("t", s.id), y: .value("v", s.value))
                .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)],
                                                startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("t", s.id), y: .value("v", s.value))
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: 1.2))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...max(upperBound ?? history.max, 0.0001))
        .chartXScale(domain: (history.samples.last.map { $0.id - history.capacity + 1 } ?? 0)...(history.samples.last?.id ?? history.capacity))
        .frame(height: height)
    }
}

/// Two overlaid series (e.g. download/upload) sharing one auto-scaled axis.
struct DualSparkline: View {
    let a: History, b: History
    var tintA: Color = .download, tintB: Color = .upload
    var height: CGFloat = 36

    var body: some View {
        let top = max(a.max, b.max, 1024)
        let last = max(a.samples.last?.id ?? 0, b.samples.last?.id ?? 0)
        Chart {
            ForEach(a.samples) { s in
                AreaMark(x: .value("t", s.id), y: .value("v", s.value), series: .value("s", "a"))
                    .foregroundStyle(tintA.opacity(0.25)).interpolationMethod(.monotone)
                LineMark(x: .value("t", s.id), y: .value("v", s.value), series: .value("s", "a"))
                    .foregroundStyle(tintA).lineStyle(StrokeStyle(lineWidth: 1.2)).interpolationMethod(.monotone)
            }
            ForEach(b.samples) { s in
                LineMark(x: .value("t", s.id), y: .value("v", s.value), series: .value("s", "b"))
                    .foregroundStyle(tintB).lineStyle(StrokeStyle(lineWidth: 1.2)).interpolationMethod(.monotone)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: 0...top)
        .chartXScale(domain: (last - a.capacity + 1)...max(last, 1))
        .frame(height: height)
    }
}

extension Color {
    /// True for pale colours where dark glyphs read better than white ones.
    ///
    /// Theme colours are dynamic (a different shade for light and dark), so this must resolve them
    /// in the view's own environment. `NSColor(self)` would resolve against whatever appearance
    /// AppKit has current mid-render, which can differ between passes, flipping the glyph between
    /// black and white and making badge icons flicker.
    func isLight(in environment: EnvironmentValues) -> Bool {
        let c = resolve(in: environment)
        // Pastels (luminance > 0.4) get dark glyphs; saturated mid-tones keep white, as macOS does.
        return 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue > 0.4
    }
}
