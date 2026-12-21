import AppKit
import ServiceManagement
import SwiftUI

// Settings are laid out like Monterey preference panes: toolbar tabs (see SettingsWindow) and
// `.columns` forms with right-aligned labels and checkboxes.

private let paneWidth: CGFloat = 500

private extension View {
    func pane() -> some View {
        self.formStyle(.columns)
            .toggleStyle(.checkbox)
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(width: paneWidth, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Small grey explanatory text under a control, indented to the control column.
private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 300, alignment: .leading)
    }
}

// MARK: - General

struct GeneralPane: View {
    @AppStorage("refreshInterval") private var refreshInterval = 2.0
    @StateObject private var login = LoginItem()
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        Form {
            LabeledContent("Refresh every:") {
                Picker("Refresh every:", selection: $refreshInterval) {
                    Text("1 second").tag(1.0)
                    Text("2 seconds").tag(2.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                }
                .labelsHidden()
                .frame(width: 120, alignment: .leading)
                .onChange(of: refreshInterval) { _, v in Monitor.shared.interval = v }
            }

            LabeledContent("Startup:") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Open Gauge at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                    if let error = login.error { Note(error).foregroundStyle(.red) }
                }
            }

            LabeledContent("Updates:") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Check for updates automatically", isOn: $updates.automatic)
                    HStack(spacing: 8) {
                        Button("Check Now") { Task { await updates.check(userInitiated: true) } }
                            .disabled(updates.checking)
                        Button("What's New") { updates.showWhatsNew() }
                        if updates.checking {
                            ProgressView().controlSize(.small)
                        } else if let status = updates.status {
                            Text(status).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    Note("You have version \(updates.currentVersion). Checking asks GitHub for its list of releases; nothing else is sent.")
                }
            }
        }
        .pane()
    }
}

// MARK: - Menu Bar

struct MenuBarPane: View {
    @AppStorage("bar.cpu") private var showCPU = true
    @AppStorage("bar.memory") private var showMemory = true
    @AppStorage("bar.gpu") private var showGPU = false
    @AppStorage("bar.temp") private var showTemp = true
    @AppStorage("bar.fan") private var showFan = false
    @AppStorage("bar.network") private var showNetwork = false
    @AppStorage("bar.battery") private var showBattery = false
    @AppStorage("bar.style") private var style: BarStyle = .bars
    @AppStorage("bar.cpuPerCore") private var cpuPerCore = true
    @AppStorage("bar.animate") private var animate = true

    var body: some View {
        Form {
            LabeledContent("Style:") {
                Picker("Style:", selection: $style) {
                    ForEach(BarStyle.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(width: 150, alignment: .leading)
            }

            LabeledContent("Meters:") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Show one bar per CPU core", isOn: $cpuPerCore).disabled(style == .values)
                    Toggle("Animate changes", isOn: $animate).disabled(style == .values)
                }
                .padding(.bottom, 10)
            }

            LabeledContent("Show:") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("CPU usage", isOn: $showCPU)
                    Toggle("GPU usage", isOn: $showGPU)
                    Toggle("Memory usage", isOn: $showMemory)
                    Toggle("CPU temperature", isOn: $showTemp)
                    Toggle("Fan speed", isOn: $showFan)
                    Toggle("Network activity", isOn: $showNetwork)
                    Toggle("Battery", isOn: $showBattery)
                    Note("On MacBooks with a notch, macOS hides menu bar items that don't fit. If Gauge disappears, use the Bars style or show fewer items.")
                        .padding(.top, 4)
                }
            }
        }
        .pane()
    }
}

// MARK: - Appearance

struct AppearancePane: View {
    @ObservedObject var theme = ThemeStore.shared
    @AppStorage(IconStyle.defaultsKey) private var iconStyle: IconStyle = .horizon
    @AppStorage(IconStyle.followSystemKey) private var followClear = true
    @StateObject private var editor = SheetToggle()

    private let grid = Array(repeating: GridItem(.fixed(72), spacing: 14), count: 3)

    var body: some View {
        Form {
            LabeledContent("Theme:") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Colours for the panel and menu bar meters.")
                        .font(.system(size: 13))
                    LazyVGrid(columns: grid, alignment: .leading, spacing: 12) {
                        ForEach(Theme.presets) { preset in
                            ThemeThumbnail(name: preset.name, theme: preset.theme,
                                           selected: theme.selection == preset.id) { theme.selection = preset.id }
                        }
                        ThemeThumbnail(name: "Wallpaper", theme: theme.wallpaperTheme ?? .system,
                                       selected: theme.selection == "wallpaper", symbol: "photo") {
                            theme.selection = "wallpaper"
                            theme.refreshWallpaperIfNeeded(force: true)
                        }
                        ThemeThumbnail(name: "Custom", theme: theme.custom,
                                       selected: theme.selection == "custom", symbol: "paintpalette") {
                            theme.selection = "custom"
                        }
                    }
                    .frame(width: 244, alignment: .leading)

                    if theme.selection == "wallpaper" {
                        HStack(spacing: 8) {
                            Note(theme.wallpaperStatus ?? "Reading wallpaper…")
                            Button("Refresh") { theme.refreshWallpaperIfNeeded(force: true) }.controlSize(.small)
                        }
                    } else if theme.selection == "custom" {
                        Button("Edit Colours…") { editor.shown = true }.controlSize(.small)
                    } else {
                        Button("Customise…") { theme.customizeCurrent(); editor.shown = true }.controlSize(.small)
                    }
                }
            }

            LabeledContent("App icon:") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Shown in About, alerts and the app switcher.").font(.system(size: 13))
                    HStack(spacing: 10) {
                        ForEach(IconStyle.allCases) { style in
                            IconThumbnail(style: style, palette: .forTheme(theme.theme, id: theme.selection),
                                          selected: iconStyle == style) {
                                iconStyle = style
                                theme.apply()
                            }
                        }
                    }
                    Toggle("Use Clear when macOS icons are set to Clear", isOn: $followClear)
                        .onChange(of: followClear) { _, _ in theme.apply() }
                    Note("Finder and the Apps list keep the Horizon icon.")
                }
                .padding(.bottom, 10)
            }

            LabeledContent("Options:") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Colour menu bar meters", isOn: $theme.coloredMenuBar)
                    Toggle("Tint panel background", isOn: $theme.tintPanel)
                }
            }

        }
        .pane()
        .onAppear {   // dev aid: GAUGE_OPEN_COLOURS=1 opens the editor (for screenshots)
            if ProcessInfo.processInfo.environment["GAUGE_OPEN_COLOURS"] != nil { editor.shown = true }
        }
        .sheet(isPresented: $editor.shown) { ColourEditor(store: theme) { editor.shown = false } }
    }
}

/// AppKit's minimal colour well: a plain rounded swatch that opens the system colour popover.
/// (SwiftUI's ColorPicker only offers the older bordered well.)
private struct SwatchWell: NSViewRepresentable {
    @Binding var color: NSColor

    func makeNSView(context: Context) -> NSColorWell {
        let well = NSColorWell(style: .minimal)
        well.supportsAlpha = false
        well.color = color
        well.target = context.coordinator
        well.action = #selector(Coordinator.changed(_:))
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.parent = self
        if well.color != color { well.color = color }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject {
        var parent: SwatchWell
        init(_ parent: SwatchWell) { self.parent = parent }
        @objc func changed(_ sender: NSColorWell) { parent.color = sender.color }
    }
}

/// Holds sheet visibility (no `@State` with Command Line Tools).
@MainActor
private final class SheetToggle: ObservableObject {
    @Published var shown = false
}

/// The custom theme's colours, grouped like the panel's modules, with every well in one column.
private struct ColourEditor: View {
    @ObservedObject var store: ThemeStore
    let done: () -> Void

    private typealias Role = (String, WritableKeyPath<Theme, RGB>)
    private let left: [(String, [Role])] = [
        ("Processor", [("CPU", \.cpu), ("CPU system", \.cpuSystem), ("GPU", \.gpu)]),
        ("Memory", [("App", \.memory), ("Wired", \.memoryWired), ("Compressed", \.memoryCompressed)]),
        ("Levels", [("Normal", \.good), ("Warning", \.warn), ("Critical", \.bad)]),
    ]
    private let right: [(String, [Role])] = [
        ("Network", [("Download", \.download), ("Upload", \.upload)]),
        ("Storage", [("Disk", \.disk), ("Read", \.diskRead), ("Write", \.diskWrite)]),
        ("Other", [("Sensors", \.sensors), ("Fans", \.fan), ("Battery", \.battery),
                   ("Devices", \.devices), ("Processes", \.processes)]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Custom Colours").font(.system(size: 15, weight: .semibold))
            HStack(alignment: .top, spacing: 36) {
                column(left)
                column(right)
            }
            HStack {
                Text("Colours adjust automatically for light and dark backgrounds.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private func column(_ groups: [(String, [Role])]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(groups, id: \.0) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(group.1, id: \.0) { role in
                        HStack(spacing: 10) {
                            SwatchWell(color: Binding(
                                get: { store.custom[keyPath: role.1].nsColor },
                                set: { store.custom[keyPath: role.1] = RGB($0) }
                            ))
                            .frame(width: 38, height: 22)
                            Text(role.0).font(.system(size: 13))
                        }
                    }
                }
            }
        }
        .frame(width: 170, alignment: .leading)
    }

}

/// A theme preview in the style of Monterey's Appearance thumbnails: a small rendered
/// "panel" with the theme's colours, the name underneath, and an accent ring when selected.
private struct ThemeThumbnail: View {
    let name: String
    let theme: Theme
    let selected: Bool
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(white: 0.16))
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(theme.swatch.enumerated()), id: \.offset) { i, c in
                            Capsule().fill(c).frame(width: 5, height: CGFloat([22, 14, 18, 10, 16][i % 5]))
                        }
                    }
                    .padding(.top, 8)
                    if let symbol {
                        Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(5)
                    }
                }
                .frame(width: 64, height: 42)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                .padding(2.5)
                .overlay(RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))

                Text(name).font(.system(size: 11, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One app-icon design, drawn live in the current theme's colours.
private struct IconThumbnail: View {
    let style: IconStyle
    let palette: IconPalette
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    // Clear is glass, so show it over something colourful the way the Dock would.
                    if style == .clear {
                        // Same size and corner as the icon's tile (824/1024 of the frame, radius 230).
                        RoundedRectangle(cornerRadius: 12.6, style: .continuous)
                            .fill(LinearGradient(colors: [palette.glyphStart, palette.glyphAccent],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 45, height: 45)
                    }
                    AppIconView(palette: palette, style: style)
                        .scaleEffect(56.0 / 1024).frame(width: 56, height: 56)
                }
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
                Text(style.label).font(.system(size: 11, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - About

struct AboutPane: View {
    @ObservedObject private var theme = ThemeStore.shared   // icon follows the theme
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable().frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 6) {
                Text("Gauge").font(.system(size: 20, weight: .semibold))
                Text("Version \(version)").foregroundStyle(.secondary)
                Text("A free, open-source system monitor for the menu bar.\nNo accounts and no telemetry. The only network request is the optional update check.")
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                Text("Released under the MIT License.").foregroundStyle(.secondary).padding(.top, 2)
                HStack(spacing: 10) {
                    Button("Check for Updates…") { Task { await UpdateChecker.shared.check(userInitiated: true) } }
                    Button("What's New") { UpdateChecker.shared.showWhatsNew() }
                    Button("View on GitHub") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/\(UpdateChecker.repository)")!)
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: paneWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Login item

@MainActor
final class LoginItem: ObservableObject {
    @Published var enabled = SMAppService.mainApp.status == .enabled
    @Published var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        enabled = SMAppService.mainApp.status == .enabled
    }
}
