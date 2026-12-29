//
//  BrowserSession+Commands.swift
//  Luna
//
//  The work behind §20.1's page and tab menu items: page zoom, a reload that means it,
//  copying the address, and the two bulk tab commands.
//
//  Here rather than in `BrowserSession+Tabs` because that file is the tab
//  lifecycle and this is a drawer of commands — and because a menu command
//  needs something the lifecycle does not: an honest answer to "can you do this
//  right now", so the item dims instead of doing nothing. Hence each `can…` and
//  `do…` pair.
//

import AppKit
import BrowserKit

extension BrowserSession {

    // MARK: - The page

    /// What the active tab is showing, live — `state.url` rather than the tab
    /// row, which is a pass behind during an in-tab navigation.
    var activeURL: URL? {
        guard let id = activeTabID else { return nil }
        return controller(for: id)?.state.url ?? tab(id)?.url
    }

    /// The page's own title, falling back to the row's and then to the host.
    /// Never empty: it is about to be the visible half of a Markdown link, and
    /// `[](https://…)` is not a link anybody can click.
    var activeTitle: String { activeTabID.map(linkTitle(of:)) ?? "" }

    func linkTitle(of id: UUID) -> String {
        let live = controller(for: id)?.state.title ?? ""
        let stored = tab(id)?.title ?? ""
        let title = live.isEmpty ? stored : live
        guard title.isEmpty else { return title }
        return (controller(for: id)?.state.url ?? tab(id)?.url)?.host(percentEncoded: false) ?? ""
    }

    /// ⌥⌘R. `reloadFromOrigin` rather than `reload`: the point of asking twice
    /// is to get past the cache, and `reload` is allowed to answer out of it.
    func reloadIgnoringCache() {
        activeController?.reloadFromOrigin()
    }

    // MARK: - Zoom (§20.1)

    /// The ladder both zoom commands walk. Safari's, give or take: fine steps
    /// around 100 % where the user is nudging, coarse ones at the ends where
    /// they have already decided.
    static let zoomLevels: [CGFloat] = [0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    var pageZoom: CGFloat {
        activeController?.webView?.pageZoom ?? 1
    }

    /// Moves `steps` rungs up or down the ladder from wherever the page is now,
    /// and keeps the new zoom for the site (§18.2).
    func zoomPage(by steps: Int) {
        guard let webView = activeController?.webView else { return }
        let levels = Self.zoomLevels
        let current = webView.pageZoom
        // Nearest rung, not an exact match: a page can arrive carrying a zoom
        // that is between two of ours, and `firstIndex(of:)` on a `CGFloat`
        // would then start counting from the bottom of the ladder.
        let nearest = levels.indices.min { abs(levels[$0] - current) < abs(levels[$1] - current) } ?? 0
        let next = min(max(nearest + steps, 0), levels.count - 1)
        guard levels[next] != current else { return }
        setSiteZoom(levels[next])
    }

    /// Actual Size: back to 100 %, and the site forgets its zoom.
    func resetPageZoom() {
        setSiteZoom(1)
    }

    /// The zoom goes to every open tab on the same site, not only the one in
    /// front, so two tabs of one site never disagree about its size. A page
    /// with no host is zoomed but has no site to keep it for.
    private func setSiteZoom(_ zoom: CGFloat) {
        guard let controller = activeController, let webView = controller.webView else { return }
        let host = webView.url?.host(percentEncoded: false).flatMap { $0.isEmpty ? nil : $0 }
        webView.pageZoom = zoom
        if let host {
            controller.sitePermissions.setZoom(Double(zoom), forHost: host)
            for tab in allTabs(includeArchived: false) {
                guard let other = self.controller(for: tab.id), other !== controller,
                      other.webView?.url?.host(percentEncoded: false) == host
                else { continue }
                other.applySiteZoom()
            }
        }
        PageToast.zoom(zoom, host: host).show(in: hostWindow)
    }

    var canZoom: Bool { activeController?.webView != nil }

    // MARK: - Copying the address (§11.2)

    /// Replaces the pasteboard, which is what every Copy does.
    func copyActiveURL(asMarkdown: Bool) {
        guard let url = activeURL else { return }
        let text = asMarkdown ? "[\(activeTitle)](\(url.absoluteString))" : url.absoluteString
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        (asMarkdown ? PageToast.markdownCopied : .linkCopied).show(in: hostWindow)
    }

    // MARK: - A folder's links (§3.4b)

    /// Every page in the folder, in drawn order — one per line as text, or one
    /// `[title](url)` per line for the menu's ⌥ alternate.
    func copyLinks(ofGroup id: UUID, asMarkdown: Bool = false, to pasteboard: NSPasteboard = .general) {
        let tabs = members(ofGroup: id).filter { $0.url != Self.blankPage }
        guard !tabs.isEmpty else { return }
        if asMarkdown {
            LunaServices.writeMarkdown(tabs.map { (linkTitle(of: $0.id), $0.url) }, to: pasteboard)
        } else {
            LunaServices.write(tabs.map(\.url), to: pasteboard)
        }
        (tabs.count == 1 ? PageToast.linkCopied : .linksCopied(tabs.count)).show(in: hostWindow)
    }

    /// Chrome's `kNumBookmarkUrlsBeforePrompting`: past this, a paste asks
    /// before it opens a window's worth of tabs.
    static let pasteAsksAbove = 15

    /// Opens the links on the clipboard as tabs at `landing`, in the
    /// clipboard's order. Read only here, inside the user's paste: reading the
    /// general pasteboard anywhere else is macOS's "Allow Paste" prompt.
    @discardableResult
    func pasteLinks(from pasteboard: NSPasteboard = .general, at landing: SidebarDestination) -> [UUID] {
        let links = LunaServices.links(on: pasteboard)
        if links.isEmpty {
            PageToast.noLinksToPaste.show(in: hostWindow)
            return []
        }
        if links.count > Self.pasteAsksAbove {
            PageToast.openLinks(links.count) { [weak self] in self?.openTabs(links, at: landing) }.show(in: hostWindow)
            return []
        }
        return openTabs(links, at: landing)
    }

    /// The folder menu's Paste Links: after the folder's last tab.
    @discardableResult
    func pasteLinks(from pasteboard: NSPasteboard = .general, intoGroup id: UUID) -> [UUID] {
        guard let group = group(id) else { return [] }
        return pasteLinks(
            from: pasteboard,
            at: SidebarDestination(kind: group.kind, groupID: id, index: members(ofGroup: id).count)
        )
    }

    /// A rendered Markdown page's copy button.
    func tabController(_ controller: TabController, didCopyCode code: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        guard controller.id == activeTabID else { return }
        PageToast.codeCopied.show(in: hostWindow)
    }

    /// Three answers, so a prompt rather than a toast. Saving has stopped
    /// until one is given; the editor keeps the text meanwhile.
    func tabController(_ controller: TabController, markdownChangedOnDisk url: URL) {
        guard let window = hostWindow, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "“\(url.lastPathComponent)” changed on disk")
        alert.informativeText = String(localized: """
        Something else changed this file after Luna opened it, so Luna stopped saving. Your text is still in the editor.
        """)
        alert.addButton(withTitle: String(localized: "Keep Editing"))
        alert.addButton(withTitle: String(localized: "Save Mine Over It"))
        alert.addButton(withTitle: String(localized: "Reload from Disk"))
        alert.beginSheetModal(for: window) { [weak controller] response in
            switch response {
            case .alertSecondButtonReturn: controller?.resolveDiskConflict(keepMine: true)
            case .alertThirdButtonReturn: controller?.resolveDiskConflict(keepMine: false)
            default: break
            }
        }
    }

    // MARK: - Bulk tab commands

    /// The Today tabs of the Space on screen. Favorites and Pinned tabs are not
    /// in it by definition — §6.1 is that a tile is a place you keep, and a
    /// command called "Close All Tabs" is not an invitation to lose them.
    var closableTabs: [UUID] {
        tabs.filter { $0.kind == .today }.map(\.id)
    }

    /// ⇧⌘K. Archives every Today tab in the Space, as one undo step.
    ///
    /// `closeTab` registers its own undo per tab, so without the grouping a user
    /// who closed forty tabs would need forty ⌘Z to get them back — each one
    /// silently restoring a tab they had stopped expecting.
    func closeAllTabs() {
        let doomed = closableTabs
        guard !doomed.isEmpty else { return }
        undoManager.beginUndoGrouping()
        for id in doomed { closeTab(id) }
        undoManager.endUndoGrouping()
        undoManager.setActionName(String(localized: "Close All Tabs"))
        PageToast.archived(doomed.count).show(in: hostWindow)
    }

    /// The tabs §6.3's clock would take on its next pass — the same rule, asked
    /// early. Empty when auto-archive is set to "never", which is the setting
    /// saying this command has nothing to do.
    var staleTabs: [UUID] {
        AutoArchive.idleTabs(
            allTabs(includeArchived: false),
            now: Date(),
            hours: TabLifecycle.autoArchiveHours,
            excluding: visibleTabIDs,
            activity: TabLifecycle.liveActivity(in: self)
        )
    }

    /// ⌥⌘K. Runs §6.3's sweep now instead of waiting for the hour it would have
    /// happened on its own.
    ///
    /// The same rule as the clock, not a second one. A "clean up" that used
    /// its own idea of stale would archive tabs the settings say to keep, and
    /// the user would have no way to find out which idea they had just invoked.
    func cleanUpTabs() {
        let doomed = staleTabs
        guard !doomed.isEmpty else { return }
        undoManager.beginUndoGrouping()
        for id in doomed { closeTab(id) }
        undoManager.endUndoGrouping()
        undoManager.setActionName(String(localized: "Clean Up Tabs"))
        PageToast.archived(doomed.count).show(in: hostWindow)
    }

    // MARK: - Tiles

    /// The active tab, if it is a tile with a home address to go back to.
    /// `pinnedURL` is nil for every kind but `.essential` (§6.1).
    var resettablePinnedTab: Tab? {
        guard let id = activeTabID, let tab = tab(id), tab.pinnedURL != nil else { return nil }
        return tab
    }

    /// Sends the tile back to the address it was pinned at, dropping the history
    /// it wandered off into. The same call `closeTab` makes on a tile, which is
    /// the point: this is that behaviour with a name and a menu item.
    func resetPinnedTabToBaseURL() {
        guard let tab = resettablePinnedTab else { return }
        sendTileHome(tab.id, in: tab.spaceID)
    }
}
