import AppKit
import Foundation

/// Checks GitHub Releases for a newer version of Gauge.
///
/// This is Gauge's only network request. It runs when the user clicks "Check Now", or once a day
/// if they've opted in to automatic checks (off by default). It sends nothing but a plain GET to
/// GitHub's public API. Updates are never installed silently: "Download" opens the release page,
/// so macOS's normal download checks still apply.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let repository = "Jonathan-KAB/gauge"
    private static let autoKey = "updates.automatic"
    private static let lastCheckKey = "updates.lastCheck"
    private static let skippedKey = "updates.skippedVersion"
    private static let interval: TimeInterval = 24 * 60 * 60

    struct Release: Equatable {
        var version: String
        var name: String
        var notes: String
        var pageURL: URL
    }

    @Published private(set) var latest: Release?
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

    /// Call once at launch: checks now if due, then re-evaluates every few hours.
    func start() {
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
            let release = try await Self.fetchLatest()
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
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

    // MARK: UI

    func presentUpdateAlert(_ release: Release) {
        StatusController.shared.closePopover()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Gauge \(release.version) is available"
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        alert.informativeText = "You have version \(currentVersion)."
            + (notes.isEmpty ? "" : "\n\n" + Self.plainText(fromMarkdown: notes, limit: 900))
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
    }

    private static func fetchLatest() async throws -> Release {
        // /releases/latest already excludes drafts and pre-releases.
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Gauge-macOS", forHTTPHeaderField: "User-Agent")   // GitHub requires a UA
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let r = try JSONDecoder().decode(APIRelease.self, from: data)
        let version = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
        return Release(version: version, name: r.name ?? r.tag_name, notes: r.body ?? "", pageURL: r.html_url)
    }

    // MARK: Helpers

    /// Numeric dotted-version comparison ("0.10.0" > "0.9.2"); non-numeric parts count as 0.
    static func isNewer(_ a: String, than b: String) -> Bool {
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

    /// Release notes are Markdown; NSAlert shows plain text, so strip the common syntax.
    private static func plainText(fromMarkdown md: String, limit: Int) -> String {
        var lines: [String] = []
        for raw in md.components(separatedBy: .newlines) {
            var line = raw
            while line.hasPrefix("#") { line.removeFirst() }
            line = line.replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- ") || line.hasPrefix("* ") { line = "• " + line.dropFirst(2) }
            lines.append(line)
        }
        var text = lines.joined(separator: "\n")
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        if text.count > limit { text = String(text.prefix(limit)) + "…" }
        return text
    }
}
