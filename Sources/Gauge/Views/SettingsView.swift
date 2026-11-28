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
                        if updates.checking {
                            ProgressView().controlSize(.small)
                        } else if let status = updates.status {
                            Text(status).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    Note("You have version \(updates.currentVersion). Checking asks GitHub for the latest release; nothing else is sent.")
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
                    } else if theme.selection != "custom" {
                        Button("Customise…") { theme.customizeCurrent() }.controlSize(.small)
                    }
                }
            }

            LabeledContent("Options:") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Colour menu bar meters", isOn: $theme.coloredMenuBar)
                    Toggle("Tint panel background", isOn: $theme.tintPanel)
                }
            }

            if theme.selection == "custom" {
                Spacer().frame(height: 6)
                LabeledContent("Colours:") {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                        ForEach(Array(stride(from: 0, to: Theme.roles.count, by: 2)), id: \.self) { i in
                            GridRow {
                                colourWell(Theme.roles[i])
                                if i + 1 < Theme.roles.count { colourWell(Theme.roles[i + 1]) }
                            }
                        }
                    }
                }
            }
        }
        .pane()
    }

    private func colourWell(_ role: (String, WritableKeyPath<Theme, RGB>)) -> some View {
        ColorPicker(selection: Binding(
            get: { theme.custom[keyPath: role.1].color },
            set: { theme.custom[keyPath: role.1] = RGB(NSColor($0)) }
        ), supportsOpacity: false) {
            Text(role.0).font(.system(size: 12))
        }
        .frame(width: 150, alignment: .leading)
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
