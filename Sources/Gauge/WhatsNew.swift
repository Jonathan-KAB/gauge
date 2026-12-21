import AppKit
import SwiftUI

// MARK: - Model

/// One version's notes, from the bundled changelog or from a GitHub release.
struct ReleaseNotes: Identifiable, Equatable {
    var version: String
    var date: Date?
    var blocks: [NoteBlock]
    var id: String { version }
}

struct NoteBlock: Equatable {
    enum Kind { case heading, item, text }
    let kind: Kind
    var text: String   // keeps inline Markdown (bold, code, links) for the view to render

    /// Markdown notes as headings, list items and paragraphs.
    static func parse<S: StringProtocol>(_ lines: [S]) -> [NoteBlock] {
        var blocks: [NoteBlock] = []
        var paragraph = false   // whether the last block is a paragraph that can take more lines
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { paragraph = false; continue }
            if line.hasPrefix("#") {
                blocks.append(NoteBlock(kind: .heading, text: line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
                paragraph = false
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                blocks.append(NoteBlock(kind: .item, text: String(line.dropFirst(2))))
                paragraph = false
            } else if paragraph {
                blocks[blocks.count - 1].text += " " + line
            } else {
                blocks.append(NoteBlock(kind: .text, text: line))
                paragraph = true
            }
        }
        return blocks
    }

    static func parse(_ markdown: String) -> [NoteBlock] {
        parse(markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline))
    }
}

// MARK: - Changelog

/// CHANGELOG.md, which scripts/bundle.sh copies into the app. Reading it needs no network, so
/// What's New works offline and keeps the update check Gauge's only request.
enum Changelog {
    /// Every released version in the bundled changelog, newest first. Nil when running without a
    /// bundle (swift run).
    static let bundled: [ReleaseNotes]? = {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return parse(text)
    }()

    /// Splits on `## [x.y.z] - yyyy-mm-dd` headings (Keep a Changelog). Sections that aren't a
    /// version, like Unreleased, and the preamble are skipped.
    static func parse(_ text: String) -> [ReleaseNotes] {
        var entries: [ReleaseNotes] = []
        var current: (version: String, date: Date?)?
        var lines: [Substring] = []
        func flush() {
            if let c = current { entries.append(ReleaseNotes(version: c.version, date: c.date, blocks: NoteBlock.parse(lines))) }
            lines = []
        }
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if line.hasPrefix("## ") {
                flush()
                current = heading(line.dropFirst(3))
            } else if current != nil {
                lines.append(line)
            }
        }
        flush()
        return entries.sorted { UpdateChecker.isNewer($0.version, than: $1.version) }
    }

    /// "[0.1.6] - 2026-12-10" → ("0.1.6", date); nil unless it starts with a version number.
    private static func heading(_ s: Substring) -> (String, Date?)? {
        let parts = s.split(separator: " ", omittingEmptySubsequences: true)
        guard let first = parts.first else { return nil }
        let version = first.trimmingCharacters(in: CharacterSet(charactersIn: "[]v"))
        guard version.first?.isNumber == true else { return nil }
        let date = parts.last.flatMap { try? Date(String($0), strategy: .iso8601.year().month().day()) }
        return (version, date)
    }

    /// Versions newer than `after` (if given) and no newer than `upTo`, newest first.
    static func between(_ all: [ReleaseNotes], after: String?, upTo: String) -> [ReleaseNotes] {
        all.filter { r in
            !UpdateChecker.isNewer(r.version, than: upTo)
                && (after.map { UpdateChecker.isNewer(r.version, than: $0) } ?? true)
        }
    }
}

// MARK: - Window

/// The What's New window, shown after an update and from Settings. Styled like the panel:
/// translucent, theme-tinted, with each release on a raised tile.
@MainActor
final class WhatsNewWindow {
    static let shared = WhatsNewWindow()
    private var window: NSWindow?

    func show(_ notes: [ReleaseNotes], heading: String, subtitle: String) {
        let view = WhatsNewView(heading: heading, subtitle: subtitle, notes: notes) { [weak self] in self?.window?.close() }
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        let w = window ?? NSWindow(contentRect: .zero,
                                   styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                   backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "What's New in Gauge"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        // Clear window so the view's material shows the desktop through, like the panel.
        w.isOpaque = false
        w.backgroundColor = .clear
        w.contentViewController = controller
        w.setContentSize(NSSize(width: 500, height: 580))
        w.contentMinSize = NSSize(width: 420, height: 340)
        w.center()
        window = w
        StatusController.shared.closePopover()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }
}

// MARK: - Views

/// How a changelog section is labelled: Keep a Changelog's names, plus the older release notes'
/// "New", "Improved" and "Fixes".
private struct SectionStyle {
    let symbol: String
    let tint: Color

    init(_ heading: String) {
        let h = heading.lowercased()
        if h.contains("add") || h.hasPrefix("new") || h.contains("what's new") {
            symbol = "plus"; tint = .good
        } else if h.contains("fix") {
            symbol = "wrench.adjustable.fill"; tint = .gpu
        } else if h.contains("change") || h.contains("improve") {
            symbol = "arrow.triangle.2.circlepath"; tint = .cpu
        } else if h.contains("remove") {
            symbol = "minus"; tint = .bad
        } else {
            symbol = "sparkles"; tint = .sensors
        }
    }
}

/// Release notes, newest first. In the window each release is a raised tile; `compact` drops the
/// tiles for an alert's accessory view.
struct ReleaseNotesView: View {
    let notes: [ReleaseNotes]
    var compact = false
    var current: String? = nil   // marked "Installed"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 16 : 12) {
                ForEach(notes) { release in
                    if compact { card(release) } else { card(release).padding(14).moduleBackground(cornerRadius: 14) }
                }
            }
            .padding(compact ? 8 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .scrollIndicators(.automatic)
    }

    /// Each block with the colour of the section it's in, worked out up front because SwiftUI
    /// doesn't promise to build rows in order.
    private func styled(_ blocks: [NoteBlock]) -> [(offset: Int, block: NoteBlock, style: SectionStyle?)] {
        var style: SectionStyle?
        return blocks.enumerated().map { i, b in
            if b.kind == .heading { style = SectionStyle(b.text) }
            return (i, b, style)
        }
    }

    private func card(_ release: ReleaseNotes) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Gauge \(release.version)")
                    .font(.system(size: compact ? 13 : 15, weight: .semibold, design: .rounded))
                if release.version == current {
                    Text("Installed")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(Color.accentColor)
                        .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                }
                Spacer(minLength: 8)
                if let date = release.date {
                    Text(date, format: .dateTime.day().month(.wide).year())
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            ForEach(styled(release.blocks), id: \.offset) { _, block, style in
                switch block.kind {
                case .heading:
                    tag(block.text, style ?? SectionStyle(block.text)).padding(.top, 2)
                case .item:
                    let dot = style?.tint ?? Color.secondary
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(dot).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        Text(Self.inline(block.text)).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12.5))
                case .text:
                    Text(Self.inline(block.text)).font(.system(size: 12.5))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func tag(_ title: String, _ style: SectionStyle) -> some View {
        Label(title, systemImage: style.symbol)
            .font(.system(size: 10.5, weight: .semibold))
            .textCase(.uppercase)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(style.tint)
            .background(Capsule().fill(style.tint.opacity(0.16)))
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

struct WhatsNewView: View {
    let heading: String
    let subtitle: String
    let notes: [ReleaseNotes]
    let close: () -> Void
    @ObservedObject private var theme = ThemeStore.shared   // icon and tint follow the theme

    private var current: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                    .resizable().frame(width: 56, height: 56)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(heading).font(.system(size: 19, weight: .bold, design: .rounded))
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 34)   // clear of the transparent title bar
            .padding(.bottom, 6)

            ReleaseNotesView(notes: notes, current: current)

            HStack {
                Button("All Releases") { NSWorkspace.shared.open(UpdateChecker.releasesPage) }
                Spacer()
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(.bar)
        }
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                if theme.tintPanel {
                    LinearGradient(colors: [Color.cpu.opacity(0.18), Color.gpu.opacity(0.08), .clear],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .ignoresSafeArea()
        }
    }
}
