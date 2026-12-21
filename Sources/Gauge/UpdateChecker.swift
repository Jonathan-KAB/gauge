import AppKit
import Foundation
import SwiftUI

/// Checks GitHub Releases for a newer version of Gauge.
///
/// This is Gauge's only network request. It runs when the user clicks "Check Now", or once a day
/// if they've opted in to automatic checks (off by default). It sends nothing but a plain GET to
/// GitHub's public API. Updates are never installed silently: "Download" opens the release page,
/// so macOS's normal download checks still apply.
///
/// It also notices when a newer version has just started and shows what changed, from the
/// changelog bundled in the app, so that needs no network request.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let repository = "Jonathan-KAB/gauge"
    private static let autoKey = "updates.automatic"
    private static let lastCheckKey = "updates.lastCheck"
    private static let skippedKey = "updates.skippedVersion"
    private static let lastRunKey = "updates.lastRunVersion"
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases")!
    private static let interval: TimeInterval = 24 * 60 * 60

    struct Release: Equatable {
        var version: String
        var name: String
        var notes: String
        var pageURL: URL
        var date: Date? = nil

        var releaseNotes: ReleaseNotes { ReleaseNotes(version: version, date: date, blocks: NoteBlock.parse(notes)) }
    }

    @Published private(set) var latest: Release?
    /// Published releases from the last check, newest first.
    private(set) var recent: [Release] = []
    @Published private(set) var checking = false
    @Published private(set) var status: String?
    @Published var automatic: Bool {
        didSet {
            UserDefaults.standard.set(automatic, forKey: Self.autoKey)
            if automatic { checkIfDue() }
        }
    }

    private var timer: Timer?

    private init() {
        automatic = UserDefaults.standard.bool(forKey: Self.autoKey)
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// A newer release exists and the user hasn't chosen to skip it.
    var updateAvailable: Bool {
        guard let latest else { return false }
        return Self.isNewer(latest.version, than: currentVersion)
            && UserDefaults.standard.string(forKey: Self.skippedKey) != latest.version
    }

    /// Call once at launch: shows what's new if this version is newer than the one that ran
    /// last, checks for updates now if due, then re-evaluates every few hours.
    func start() {
        showWhatsNewAfterUpdate()
        checkIfDue()
        let t = Timer(timeInterval: 6 * 60 * 60, repeats: true) { _ in
            MainActor.assumeIsolated { UpdateChecker.shared.checkIfDue() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func checkIfDue() {
        guard automatic else { return }
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) >= Self.interval else { return }
        Task { await check(userInitiated: false) }
    }

    func check(userInitiated: Bool) async {
        guard !checking else { return }
        checking = true
        status = "Checking…"
        defer { checking = false }

        do {
            let releases = try await Self.fetchReleases()
            guard let release = releases.first else { throw URLError(.cannotParseResponse) }
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            recent = releases
            latest = release
            let newer = Self.isNewer(release.version, than: currentVersion)
            status = newer ? "Version \(release.version) is available." : "Gauge is up to date."
            if userInitiated {
                if newer {
                    // A manual check overrides an earlier "skip".
                    UserDefaults.standard.removeObject(forKey: Self.skippedKey)
                    presentUpdateAlert(release)
                } else {
                    alert(title: "You're up to date",
                          message: "Gauge \(currentVersion) is the latest version.")
                }
            }
        } catch {
            status = "Couldn't check for updates."
            if userInitiated {
                alert(title: "Couldn't check for updates",
                      message: "Make sure you're connected to the internet and try again.\n\n\(error.localizedDescription)")
            }
        }
    }

    func openReleasePage() {
        let url = latest?.pageURL ?? URL(string: "https://github.com/\(Self.repository)/releases/latest")!
        NSWorkspace.shared.open(url)
    }

    func skipLatest() {
        guard let latest else { return }
        UserDefaults.standard.set(latest.version, forKey: Self.skippedKey)
        objectWillChange.send()
    }

    // MARK: What's new

    /// Records the version that's running. If it's newer than the one that ran last, shows the
    /// changelog for every version in between.
    private func showWhatsNewAfterUpdate() {
        // A bare executable (swift run) has no version or bundled changelog.
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") != nil,
              let changelog = Changelog.bundled else { return }
        let defaults = UserDefaults.standard
        let current = currentVersion
        let previous = defaults.string(forKey: Self.lastRunKey)
        defaults.set(current, forKey: Self.lastRunKey)

        let shown: [ReleaseNotes]
        if let previous {
            guard Self.isNewer(current, than: previous) else { return }
            shown = Changelog.between(changelog, after: previous, upTo: current)
        } else {
            // 0.1.6 and earlier didn't record themselves. Gauge only saves a setting once you've
            // changed it, so any saved setting means this is an update: show this version's notes.
            // A fresh install has none, and gets no window.
            guard Self.hasUsedGaugeBefore(defaults) else { return }
            shown = changelog.filter { $0.version == current }
        }
        guard !shown.isEmpty else { return }
        // Let the menu bar item settle first, so the window isn't the first thing to appear.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated {
                WhatsNewWindow.shared.show(shown, heading: "Gauge has been updated to \(current)",
                                           subtitle: previous.map { "Here's what's changed since \($0)." }
                                               ?? "Here's what's new in this version.")
            }
        }
    }

    private static func hasUsedGaugeBefore(_ defaults: UserDefaults) -> Bool {
        let ours = ["theme.", "bar.", "icon.", "updates.", "refreshInterval", "processSort"]
        let keys = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?.keys
        return keys?.contains { key in key != lastRunKey && ours.contains { key.hasPrefix($0) } } ?? false
    }

    /// Settings → What's New: the bundled changelog up to this version.
    func showWhatsNew() {
        guard let changelog = Changelog.bundled else { NSWorkspace.shared.open(Self.releasesPage); return }
        let notes = Changelog.between(changelog, after: nil, upTo: currentVersion)
        guard !notes.isEmpty else { NSWorkspace.shared.open(Self.releasesPage); return }
        WhatsNewWindow.shared.show(notes, heading: "What's New in Gauge",
                                   subtitle: "Every version of Gauge, newest first.")
    }

    // MARK: UI

    func presentUpdateAlert(_ release: Release) {
        StatusController.shared.closePopover()
        NSApp.activate(ignoringOtherApps: true)
        // Every release since the running one, so nothing skipped goes unmentioned.
        let since = recent.filter {
            Self.isNewer($0.version, than: currentVersion) && !Self.isNewer($0.version, than: release.version)
        }
        let notes = (since.isEmpty ? [release] : since).map(\.releaseNotes)
        let alert = NSAlert()
        alert.messageText = "Gauge \(release.version) is available"
        alert.informativeText = "You have version \(currentVersion)."
            + (notes.count > 1 ? " Here's what's changed in the \(notes.count) releases since." : "")
        if notes.contains(where: { !$0.blocks.isEmpty }) {
            let size = NSSize(width: 420, height: 260)
            let host = NSHostingView(rootView: ReleaseNotesView(notes: notes, compact: true)
                .frame(width: size.width, height: size.height))
            host.frame = NSRect(origin: .zero, size: size)
            alert.accessoryView = host
        }
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch alert.runModal() {
        case .alertFirstButtonReturn: openReleasePage()
        case .alertThirdButtonReturn: skipLatest()
        default: break
        }
    }

    private func alert(title: String, message: String) {
        StatusController.shared.closePopover()
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.runModal()
    }

    // MARK: Networking

    private struct APIRelease: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let draft: Bool
        let prerelease: Bool
        let published_at: String?
    }

    /// Published releases, newest first. One request covers both the newest version and the
    /// notes of every release since the running one.
    private static func fetchReleases() async throws -> [Release] {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=30")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Gauge-macOS", forHTTPHeaderField: "User-Agent")   // GitHub requires a UA
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode([APIRelease].self, from: data)
            .filter { !$0.draft && !$0.prerelease }
            .map { r in
                let version = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
                return Release(version: version, name: r.name ?? r.tag_name, notes: Self.withoutInstallSteps(r.body ?? ""),
                               pageURL: r.html_url, date: r.published_at.flatMap { try? Date($0, strategy: .iso8601) })
            }
            .sorted { isNewer($0.version, than: $1.version) }
    }

    /// Release notes end with download and install steps, which mean nothing inside the app.
    private static func withoutInstallSteps(_ notes: String) -> String {
        var kept: [Substring] = []
        var skipping = false
        for line in notes.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") {
                skipping = ["install", "requirements"].contains { t.lowercased().contains($0) }
            } else if t.hasPrefix("Download **Gauge.zip**") || t.hasPrefix("Requires macOS") {
                continue
            }
            if !skipping { kept.append(line) }
        }
        return kept.joined(separator: "\n")
    }

    // MARK: Helpers

    /// Numeric dotted-version comparison ("0.10.0" > "0.9.2"); non-numeric parts count as 0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(whereSeparator: { $0 == "." || $0 == "-" }).map { Int($0) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
