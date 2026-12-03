import AppKit
import SwiftUI

// MARK: - Palette

/// Colours for the app icon. `classic` is the default look (System theme, and the .icns in the
/// bundle); other themes derive theirs from the theme palette.
struct IconPalette {
    var backgroundTop: Color
    var backgroundBottom: Color
    var glyphStart: Color
    var glyphEnd: Color
    /// Third colour in the dial's sweep, and the glow on the horizon.
    var glyphAccent: Color

    static let classic = IconPalette(
        backgroundTop: Color(red: 0.16, green: 0.20, blue: 0.32),
        backgroundBottom: Color(red: 0.05, green: 0.06, blue: 0.10),
        glyphStart: Color(red: 0.35, green: 0.85, blue: 0.65),
        glyphEnd: Color(red: 0.25, green: 0.55, blue: 1.0),
        glyphAccent: Color(red: 0.62, green: 0.42, blue: 1.0))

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
                           glyphStart: Color(nsColor: t.cpu.nsColor), glyphEnd: Color(nsColor: t.gpu.nsColor),
                           glyphAccent: Color(nsColor: t.memory.nsColor))
    }
}

// MARK: - Designs

/// The icon designs offered in Settings → Appearance. Colours come from the theme; `clear` is a
/// frosted-glass take that Gauge switches to when macOS is set to Clear icons.
enum IconStyle: String, CaseIterable, Identifiable {
    case horizon, classic, sunrise, surface, clear
    var id: String { rawValue }
    var label: String {
        switch self {
        case .horizon: "Horizon"
        case .classic: "Classic"
        case .sunrise: "Sunrise"
        case .surface: "Surface"
        case .clear: "Clear"
        }
    }

    static let defaultsKey = "icon.style"
    static let followSystemKey = "icon.followSystemClear"

    /// The design the user picked.
    static var chosen: IconStyle {
        IconStyle(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .horizon
    }

    /// What to actually show: Clear when macOS icons are set to Clear (and the user allows it).
    static var effective: IconStyle {
        let follow = UserDefaults.standard.object(forKey: followSystemKey) as? Bool ?? true
        return follow && systemIconsAreClear ? .clear : chosen
    }

    /// macOS 26+ stores the Appearance → Icon & widget style choice in the global domain.
    static var systemIconsAreClear: Bool {
        let v = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""   // includes the global domain
        return v.localizedCaseInsensitiveContains("clear")
    }
}

/// The app icon, drawn in SwiftUI so the repo needs no binary design assets.
struct AppIconView: View {
    var palette: IconPalette = .classic
    var style: IconStyle = .horizon

    private let symbol = "gauge.with.dots.needle.67percent"
    private var tile: RoundedRectangle { RoundedRectangle(cornerRadius: 230, style: .continuous) }

    var body: some View {
        content
            .frame(width: 824, height: 824)
            .clipShape(tile)
            .overlay(style == .clear ? nil : tile.strokeBorder(.white.opacity(0.08), lineWidth: 3))
            .shadow(color: .black.opacity(style == .clear ? 0.18 : 0.35), radius: 20, y: 12)
            .frame(width: 1024, height: 1024)
    }

    private var background: some View {
        LinearGradient(colors: [palette.backgroundTop, palette.backgroundBottom], startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .horizon:
            // A big dial rising over the bottom edge, like a speedometer coming up over the horizon.
            ZStack {
                background
                LinearGradient(colors: [.clear, palette.glyphAccent.opacity(0.35), palette.glyphEnd.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
                Image(systemName: symbol).font(.system(size: 900, weight: .semibold))
                    .foregroundStyle(AngularGradient(colors: [palette.glyphStart, palette.glyphEnd,
                                                              palette.glyphAccent, palette.glyphStart],
                                                     center: .center, angle: .degrees(90)))
                    .shadow(color: palette.glyphEnd.opacity(0.6), radius: 40)
                    .offset(y: 330)
            }
        case .classic:
            ZStack {
                background
                Image(systemName: symbol).font(.system(size: 470, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [palette.glyphStart, palette.glyphEnd],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    .offset(y: 10)
            }
        case .sunrise:
            ZStack {
                background
                RadialGradient(colors: [palette.glyphEnd.opacity(0.55), palette.glyphAccent.opacity(0.25), .clear],
                               center: UnitPoint(x: 0.5, y: 1.0), startRadius: 0, endRadius: 560)
                Image(systemName: symbol).font(.system(size: 380, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [palette.glyphEnd, palette.glyphStart],
                                                    startPoint: .bottom, endPoint: .top))
                    .shadow(color: palette.glyphStart.opacity(0.5), radius: 30)
                    .offset(y: 150)
            }
        case .surface:
            ZStack {
                background
                RadialGradient(colors: [palette.glyphStart.opacity(0.35), .clear],
                               center: UnitPoint(x: 0.5, y: 0.62), startRadius: 0, endRadius: 380)
                Image(systemName: symbol).font(.system(size: 400, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [palette.glyphStart, palette.glyphEnd, palette.glyphAccent],
                                                    startPoint: .top, endPoint: .bottom))
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .offset(y: 120)
            }
        case .clear:
            // Frosted glass: a translucent tile with a lit top edge and a white, softly tinted dial.
            ZStack {
                LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.clear, palette.glyphEnd.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                Image(systemName: symbol).font(.system(size: 900, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.70)],
                                                    startPoint: .top, endPoint: .bottom))
                    .shadow(color: .white.opacity(0.35), radius: 24)
                    .offset(y: 330)
                tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.15)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 6)
            }
        }
    }
}

// MARK: - Runtime icon

/// Keeps the running app's icon (About pane, alerts, app switcher) in step with the theme, the
/// chosen design and the system's Clear icon setting.
@MainActor
enum AppIcon {
    private static var lastKey: String?
    private static var observing = false

    static func apply(_ theme: Theme, id: String) {
        // Command-line modes (--dump, --snapshot…) run before NSApplication exists.
        guard let app = NSApp else { return }
        observeSystemStyle()
        let style = IconStyle.effective
        let key = id + style.rawValue + ((try? JSONEncoder().encode(theme))?.base64EncodedString() ?? "")
        guard key != lastKey else { return }
        lastKey = key
        let renderer = ImageRenderer(content: AppIconView(palette: .forTheme(theme, id: id), style: style))
        renderer.scale = 0.5   // 512 px is plenty for every place the runtime icon appears
        if let image = renderer.nsImage { app.applicationIconImage = image }
    }

    /// There's no documented notification for the icon style; appearance changes and app
    /// activation are the moments worth re-checking.
    private static func observeSystemStyle() {
        guard !observing else { return }
        observing = true
        let refresh: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated { ThemeStore.shared.apply() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main, using: refresh)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: refresh)
    }
}
