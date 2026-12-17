//
//  LinkPicker.swift
//  Luna
//
//  Which of the page's file types to download: one switch per type with its
//  count, and one row that starts them. Built from `SiteSettingsPanel`, row
//  for row, and stood on the Downloads button, where the files then appear.
//

import AppKit

@MainActor
final class LinkPicker {

    static let controller: SiteSettingsController = {
        let controller = SiteSettingsController()
        controller.label = String(localized: "Download Linked Files")
        return controller
    }()

    enum Glyph {
        static let header = "arrow.down.circle"
        static let type = "doc"
        static let start = "arrow.down"
        static let all = [header, type, start]
    }

    let groups: [LinkHarvest.Group]
    /// Extensions switched on. The commonest starts on: it is usually the one
    /// the page is a list of.
    private(set) var chosen: Set<String>
    /// A switch moved; the start row's count is out of date.
    var onChange: (() -> Void)?

    init(groups: [LinkHarvest.Group]) {
        self.groups = groups
        chosen = groups.first.map { [$0.fileExtension] } ?? []
    }

    var chosenURLs: [URL] {
        groups.filter { chosen.contains($0.fileExtension) }.flatMap(\.urls)
    }

    func set(_ fileExtension: String, on: Bool) {
        if on { chosen.insert(fileExtension) } else { chosen.remove(fileExtension) }
        onChange?()
    }

    static func title(of group: LinkHarvest.Group) -> String {
        "\(group.fileExtension.uppercased()) (\(group.urls.count))"
    }

    var startTitle: String {
        switch chosenURLs.count {
        case 0: String(localized: "No File Types On")
        case 1: String(localized: "Download 1 File")
        case let count: String(localized: "Download \(count) Files")
        }
    }

    func content(start: @escaping ([URL]) -> Void) -> SiteSettingsContent {
        var content = SiteSettingsContent(heading: String(localized: "Download Linked Files"))
        content.symbol = Glyph.header
        content.toggles = groups.map { group in
            .init(title: Self.title(of: group), symbol: Glyph.type, isOn: chosen.contains(group.fileExtension)) { [weak self] on in
                self?.set(group.fileExtension, on: on)
            }
        }
        content.actions = [[.init(title: startTitle, symbol: Glyph.start) { [self] in
            let urls = chosenURLs
            guard !urls.isEmpty else { return }
            start(urls)
        }]]
        return content
    }

    /// Opens the picker on the Downloads button, or closes it.
    static func present(
        _ groups: [LinkHarvest.Group],
        in window: NSWindow,
        from anchor: NSView,
        edge: PopoutEdge,
        start: @escaping ([URL]) -> Void
    ) {
        let picker = LinkPicker(groups: groups)
        picker.onChange = { [weak picker] in
            guard let picker, let panel = controller.presented as? SiteSettingsPanel else { return }
            panel.rows.last?.retitle(picker.startTitle)
        }
        controller.toggle(in: window, from: anchor, edge: edge, content: picker.content(start: start))
    }
}

extension PageToast {

    /// Download Linked Files on a page that links to no files.
    static let noLinkedFiles = PageToast(symbol: "arrow.down.circle", text: String(localized: "No files linked on this page"))
}
