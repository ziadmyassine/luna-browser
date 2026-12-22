//
//  TabListController+Content.swift
//  Luna
//
//  What each row draws: the one place a `Tab` or a `TabGroup` becomes a
//  `SidebarRowContent`, and the two passes that hand it to the row views on
//  screen.
//
//  Split out of `TabListController.swift` for that file's length limit.
//  Everything `content(for:)` decides is a fact about the row rather than about the list:
//  which title outranks which, whether the trailing slot is the close chip or
//  the speaker, and §3.4b's two — how far a row steps in, and whether
//  it is dimmed.
//

import AppKit
import BrowserKit

extension TabListController {

    /// `ControlService.refreshBadges`'s symbol for a folder waiting on the user.
    static let needsYouBadge = "hand.raised.fill"

    /// One tab's live state changed — title, loading, audio (§4.3). Only that
    /// row is touched, so a busy page does not redraw the list.
    func update(_ id: UUID, state: TabState) {
        liveStates[id] = state
        guard let row = list.row(of: id), let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) else {
            return
        }
        if let split = view as? SidebarSplitRow, let model = splitModel(forRow: row) {
            split.configure(model)
        } else {
            (view as? SidebarRowView)?.configure(content(for: row))
        }
    }

    func refreshVisibleRows(movingPills animated: Bool = true) {
        let visible = table.rows(in: table.visibleRect)
        // A tab that joined or left a split keeps its row, so the diff leaves
        // that row's view alone; it is the other kind of view now.
        var changedKind = IndexSet()
        for row in visible.lowerBound ..< visible.upperBound {
            guard let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) else { continue }
            if let split = view as? SidebarSplitRow {
                guard let model = splitModel(forRow: row) else {
                    changedKind.insert(row)
                    continue
                }
                split.configure(model)
                split.isSelected = row == table.selectedRow
            } else if let view = view as? SidebarRowView {
                guard list.panes(at: row) == nil else {
                    changedKind.insert(row)
                    continue
                }
                view.configure(content(for: row))
                view.isSelected = row == table.selectedRow
                view.isHovered = row == hoveredRow
            }
        }
        if !changedKind.isEmpty { table.reloadData(forRowIndexes: changedKind, columnIndexes: [0]) }
        movePills(animated: animated)
    }

    func content(for row: Int) -> SidebarRowContent {
        switch list[row] {
        case .addTab:
            // "New Tab", and it opens §9.1 rather than an empty page: a blank
            // tab is the one tab nobody wants, because the next thing you do
            // with it is reach for the address bar.
            return SidebarRowContent(title: "New Tab", symbolName: "plus")
        case .separator, .groupEnd, .none:
            return SidebarRowContent()
        case .group:
            guard let group = list.group(at: row) else { return SidebarRowContent() }
            return groupContent(group)
        case .tab:
            guard let tab = list.tab(at: row) else { return SidebarRowContent() }
            return tabContent(tab)
        }
    }

    /// §3.4b's header: the group's icon, its name, and the chevron that folds
    /// it. No trailing slot — a group is closed from its menu, which is where a
    /// command that ends several pages at once belongs.
    ///
    /// A Luna Control folder wears its app's icon and its name in the app's
    /// colour, and while it waits for the user, or is paused or stopped, that
    /// state's symbol in place of the icon. Its plate says when the agent is
    /// working, not a shimmer on the title, which lagged the whole row.
    private func groupContent(_ group: TabGroup) -> SidebarRowContent {
        // Waiting on the user is a raised hand at the row's end, and working
        // is the rover there; pause and stop still take the icon's place.
        let needsYou = controlBadges[group.id] == Self.needsYouBadge
        let badge = needsYou ? nil : controlBadges[group.id]
        let face = controlFaces[group.id]
        // Astro's folder is a folder like the user's own — no app's icon —
        // ringed in Astro's lavender (the plate, `placeControlPlates`). Astro
        // itself is on the tab it is working in, not on the folder's line as
        // well; the folder keeps only the hand, when it needs the user.
        if face?.isAstro == true {
            var content = SidebarRowContent(
                title: group.name,
                symbolName: badge ?? (group.symbolName == BrowserSession.controlFolderSymbol ? "folder" : group.symbolName),
                disclosure: group.isCollapsed ? .collapsed : .expanded
            )
            if needsYou { content.trailing = .agent(needsYou: true) }
            return content
        }
        var content = SidebarRowContent(
            title: group.name,
            symbolName: badge ?? group.symbolName,
            favicon: badge == nil ? face?.appID.flatMap(ControlAppIcon.image(for:)) : nil,
            disclosure: group.isCollapsed ? .collapsed : .expanded,
            tint: face.map { Tokens.Agent.tint(forApp: $0.appID) }
        )
        if needsYou {
            content.trailing = .agent(needsYou: true)
        } else if controlledGroupIDs.contains(group.id) {
            content.trailing = .agent(needsYou: false)
        }
        return content
    }

    func tabContent(_ tab: Tab) -> SidebarRowContent {
        let state = liveStates[tab.id]
        // §3.4a: a name the user typed outranks both the live title and the stored one.
        // The live title is the page's most current answer to a question the user has
        // already overruled.
        let pageTitle = state?.title.isEmpty == false ? (state?.title ?? "") : tab.title
        let title = tab.customTitle ?? pageTitle
        // Where the tab is now, not where the snapshot left it. `tab` is the
        // copy taken at the last `notifyChange()`, and an in-tab navigation
        // raises none — it writes the tab and publishes a `TabState`. Reading
        // the host off the snapshot is what kept the row wearing the icon of the
        // site it had already left.
        let url = state?.url ?? tab.url
        let muted = mutedTabIDs.contains(tab.id)
        let keptAwake = keptAwakeTabIDs.contains(tab.id)
        let trailing = SidebarRowContent.Trailing.Claims(
            hovered: hoveredRow.flatMap { list[$0] } == .tab(tab.id),
            needsYou: needsYouTabs.contains(tab.id),
            agentWorking: workingTabs[tab.id] != nil || astroTabs.contains(tab.id),
            devices: SidebarRowContent.Trailing.inUse(state),
            audible: state?.isPlayingAudio == true,
            muted: muted,
            keptAwake: keptAwake
        ).winner
        return SidebarRowContent(
            title: title.isEmpty ? URLPillView.domain(of: url) : title,
            // §3.4a: a chosen symbol replaces the favicon, so the row draws its symbol
            // slot instead — the path the New Tab row takes.
            symbolName: tab.customSymbolName ?? SidebarRowContent.fallbackSymbol(for: url),
            favicon: tab.customSymbolName == nil ? icons.favicon(for: url) : nil,
            hasUnread: tab.hasUnread,
            isLoading: state?.isLoading ?? false,
            trailing: trailing,
            // §3.4b: a tab inside a group steps in. A dimmed row is one that has been closed
            // once and kept — see `Tab.isDormant`.
            indent: list.group(ofTab: tab.id) == nil ? 0 : Tokens.Metric.groupIndent,
            trailingInset: list.group(ofTab: tab.id) == nil ? 0 : Tokens.Metric.groupMemberTrailingInset,
            isDormant: tab.isDormant,
            keptAwake: keptAwake
        )
    }
}

extension SidebarRowContent.Trailing {

    /// §17.8: the camera while it is on, else the microphone; nil while neither is.
    /// Paused counts as on: the page still holds the device and can take it back.
    static func inUse(_ state: TabState?) -> Self? {
        guard let state else { return nil }
        if state.camera != .off { return .devices(camera: true) }
        return state.microphone != .off ? .devices(camera: false) : nil
    }

    /// Everything that wants a tab row's one trailing slot.
    struct Claims {
        var hovered = false
        var needsYou = false
        var agentWorking = false
        var devices: SidebarRowContent.Trailing?
        var audible = false
        var muted = false
        var keptAwake = false

        /// Who gets the slot, highest first: Close under the pointer, an agent
        /// waiting on the user, an agent at work, the camera or microphone,
        /// the speaker, and last the kept-awake cup.
        var winner: SidebarRowContent.Trailing {
            if hovered { return .close }
            if needsYou { return .agent(needsYou: true) }
            if agentWorking { return .agent(needsYou: false) }
            if let devices { return devices }
            if audible || muted { return .audio(muted: muted) }
            return keptAwake ? .keptAwake : .none
        }
    }
}
