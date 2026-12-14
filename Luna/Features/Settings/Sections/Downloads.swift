//
//  Downloads.swift
//  Luna
//
//  docs/SETTINGS-SPEC.md §3.5: where downloads land, whether to ask each time,
//  and whether safe files open by themselves.
//
//  The folder is a pop-up, not an `NSPathControl`. The path control draws the
//  folder's name hard against its leading edge and its chevron against the
//  trailing one, as wide as the row allows, so the name sat inches from its
//  chevron. A pop-up keeps the two together and matches the row below.
//

import AppKit

/// A group on the General page (`SettingsGroup`).
@MainActor
final class DownloadsSection: SettingsGroup {

    static let id = "downloads"
    static let title = String(localized: "Downloads")
    static let keywords = ["files", "save to", "folder", "destination", "open safe files", "ask where", "save as"]

    /// The two rows of the segmented path (`SegmentGate`). Shown only once
    /// docs/research/DOWNLOADS.md's bench has three connections winning on
    /// the median (D17); until then the path is reachable from no switch.
    static let offersSegments = false

    /// Bytes per second, 0 for none.
    static let speedLimits = [0, 1, 5, 10, 25].map { $0 * 1024 * 1024 }

    private let folder = NSPopUpButton(frame: .zero, pullsDown: true)

    func add(to body: SettingsBody) {
        var rows = [saveLocationRow(), askEachTimeRow(), autoOpenRow()]
        if Self.offersSegments { rows += [segmentsRow(), speedLimitRow()] }
        body.card(Self.title, rows)
    }

    // MARK: Where files go

    /// A pull-down: item 0 is the title, so the button reads as the folder in
    /// force and the menu offers the only thing there is to do about it.
    private func saveLocationRow() -> (view: NSView, terms: [String]) {
        folder.isBordered = false
        folder.font = Tokens.TypeScale.settingsRow
        folder.contentTintColor = Tokens.Text.secondary
        folder.target = self
        folder.action = #selector(folderMenuChose(_:))
        refreshFolder()

        let title = String(localized: "Save files to")
        let row = SettingsRow.accessory(title, subtitle: nil, accessory: folder)
        return (view: row, terms: [title, "folder", "location", "directory"])
    }

    /// The title carries the folder's own icon, at the row's text size — a
    /// download destination is a place on disk, and the icon is what says so in
    /// less room than the path would take.
    private func refreshFolder() {
        let url = DownloadDestination.folder
        folder.removeAllItems()
        folder.addItem(withTitle: url.lastPathComponent)
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        icon.size = NSSize(width: Tokens.Metric.glyphSize, height: Tokens.Metric.glyphSize)
        folder.item(at: 0)?.image = icon
        folder.menu?.addItem(.separator())
        folder.addItem(withTitle: String(localized: "Other…"))
    }

    @objc private func folderMenuChose(_ sender: NSPopUpButton) {
        // Index 0 is the pull-down's own title and 1 is the separator; the only
        // item that does anything is the last one.
        guard sender.indexOfSelectedItem == sender.numberOfItems - 1 else { return }
        chooseFolder()
    }

    /// Luna is unsandboxed (D8), so there is no security-scoped bookmark to
    /// mint and nothing to resolve at launch — a path string is the whole of
    /// the persistence. What replaces the bookmark is the write test: TCC still
    /// applies to `~/Desktop` and `~/Documents`, and it is the one thing a
    /// permissions check can see and `isWritableFile(atPath:)` cannot.
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = DownloadDestination.folder
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        guard DownloadDestination.isWritable(chosen) else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Luna cannot save files to \u{201C}\(chosen.lastPathComponent)\u{201D}.")
            alert.informativeText = String(localized: """
            Writing a test file there failed. Either the folder is read-only, or macOS has \
            not granted Luna access to it. Pick a different folder, or grant access in \
            System Settings \u{203A} Privacy & Security \u{203A} Files and Folders.
            """)
            alert.runModal()
            // The setting is unchanged, so the control must go back to showing
            // the folder downloads will actually land in.
            refreshFolder()
            return
        }
        UserDefaults.standard.set(chosen.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        refreshFolder()
    }

    private func askEachTimeRow() -> (view: NSView, terms: [String]) {
        let title = String(localized: "Ask where to save each download")
        let row = SettingsRow.toggle(
            title,
            value: UserDefaults.standard.bool(forKey: DownloadDestination.askKey)
        ) { ask in
            UserDefaults.standard.set(ask, forKey: DownloadDestination.askKey)
        }
        return (view: row, terms: [title, "ask", "save as", "choose", "where", "location", "every time"])
    }

    // MARK: Opening

    /// Default off, and that is the point of the row rather than an
    /// oversight: Safari ships this on, and it is the setting named most often
    /// in macOS malware write-ups. "Safe" is `DownloadRisk`'s definition — an
    /// executable, a disk image or an installer package never opens by itself,
    /// whatever this is set to.
    private func autoOpenRow() -> (view: NSView, terms: [String]) {
        let title = String(localized: "Open safe files after downloading")
        let row = SettingsRow.toggle(
            title,
            value: UserDefaults.standard.bool(forKey: DownloadDestination.autoOpenKey)
        ) { open in
            UserDefaults.standard.set(open, forKey: DownloadDestination.autoOpenKey)
        }
        return (view: row, terms: [title, "open", "auto-open", "safe", "photos", "pdf"])
    }

    // MARK: Several connections

    private func segmentsRow() -> (view: NSView, terms: [String]) {
        let title = String(localized: "Download large files over several connections")
        let row = SettingsRow.toggle(
            title,
            value: UserDefaults.standard.bool(forKey: SegmentGate.enabledKey)
        ) { on in
            UserDefaults.standard.set(on, forKey: SegmentGate.enabledKey)
        }
        return (view: row, terms: [title, "faster", "speed", "parallel", "segmented", "connections"])
    }

    private func speedLimitRow() -> (view: NSView, terms: [String]) {
        let title = String(localized: "Speed limit")
        let options = Self.speedLimits.map { limit in
            limit == 0 ? String(localized: "No limit") : String(localized: "\(limit / 1024 / 1024) MB/s")
        }
        let stored = UserDefaults.standard.integer(forKey: SegmentGate.speedLimitKey)
        let row = SettingsRow.popup(
            title,
            subtitle: String(localized: "Applies to downloads over several connections"),
            options: options,
            selected: Self.speedLimits.firstIndex(of: stored) ?? 0
        ) { index in
            UserDefaults.standard.set(Self.speedLimits[index], forKey: SegmentGate.speedLimitKey)
        }
        return (view: row, terms: [title, "limit", "throttle", "bandwidth", "MB/s"])
    }
}
