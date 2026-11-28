import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            _ = ThemeStore.shared
            StatusController.shared.install(monitor: .shared)
            UpdateChecker.shared.start()
            if ProcessInfo.processInfo.environment["GAUGE_DEBUG_RENDER"] != nil {
                Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
                    FileHandle.standardError.write("renders/10s: \(StatusController.renderCount)\n".data(using: .utf8)!); StatusController.renderCount = 0
                }
            }
            if CommandLine.arguments.contains("--open-popover") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    MainActor.assumeIsolated { StatusController.shared.togglePopover() }
                }
            }
            if CommandLine.arguments.contains("--open-settings") {
                SettingsWindow.shared.show(monitor: .shared)
            }
        }
    }
}

/// Owns the Settings window: a Monterey-style preferences window with toolbar tabs, built on
/// NSTabViewController (SwiftUI's own TabView renders as a Catalina-style segmented control here).
/// A plain NSWindow we bring forward ourselves is also reliable from an accessory app, unlike SettingsLink.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(monitor: Monitor) {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.transitionOptions = []   // snap between tabs, no crossfade
            func add(_ view: some View, _ title: String, _ symbol: String) {
                let host = NSHostingController(rootView: view)
                host.sizingOptions = .preferredContentSize
                host.title = title   // propagated to the window title, like Monterey's preference windows
                let item = NSTabViewItem(viewController: host)
                item.label = title
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
                tabs.addTabViewItem(item)
            }
            add(GeneralPane(), "General", "gearshape")
            add(MenuBarPane(), "Menu Bar", "menubar.rectangle")
            add(AppearancePane(), "Appearance", "paintpalette")
            add(AboutPane(), "About", "info.circle")

            tabs.canPropagateSelectedChildViewControllerTitle = true
            if let i = ProcessInfo.processInfo.environment["GAUGE_SETTINGS_TAB"].flatMap(Int.init) {
                // Dev aid for screenshots: select a tab once the window is up.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { tabs.selectedTabViewItemIndex = i }
            }
            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        StatusController.shared.closePopover()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}
