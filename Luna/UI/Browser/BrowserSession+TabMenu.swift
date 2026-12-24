//
//  BrowserSession+TabMenu.swift
//  Luna
//
//  The verbs §3.4a's context menu adds to the §6 lifecycle: duplicate, rename,
//  change icon and mute — all about a tab's identity rather than where it sits
//  in the list or whether it has a process.
//
//  Rename and Change Icon persist; Mute does not, deliberately. A name and an
//  icon are decisions about the tab, and one that came back after a relaunch
//  under the page's own name would have thrown one away. A mute is about the
//  noise a page is making now: a tab that came back silent on the next launch,
//  with nothing on screen to say why, is a bug report.
//

import AppKit
import BrowserKit

extension BrowserSession {

    // MARK: - Duplicate

    /// Opens a second tab on the same page, directly below the first (§3.4a).
    ///
    /// With its back/forward history, not just its address. Chrome and Safari both
    /// duplicate the session rather than the URL, and it is the behaviour that makes the
    /// command worth having: you duplicate a tab to keep the trail you are on and go
    /// somewhere else from it. The blob is read off the live controller where there is
    /// one — the row's copy is only as fresh as the last settled load (§6.2).
    ///
    /// A duplicate of a §3.3 tile is an ordinary tab. A tile is a place the user put
    /// something, capped at twelve per Profile; a second copy of one is a page you want
    /// open now, which is what `.today` means.
    ///
    /// - Returns: the new tab, or nil if `id` names nothing.
    @discardableResult
    func duplicateTab(_ id: UUID) -> UUID? {
        guard let original = list.tab(id) else { return nil }
        let kind: TabKind = original.kind == .essential ? .today : original.kind
        let copy = Tab(
            spaceID: original.spaceID,
            kind: kind,
            url: original.url,
            title: original.title,
            faviconKey: original.faviconKey,
            themeColor: original.themeColor,
            // The tab it came from, which is what `parentTabID` is for (§6.5). A popup and
            // a duplicate are the same relationship: this page opened that one.
            parentTabID: original.id,
            interactionState: controllers[id]?.captureInteractionState() ?? original.interactionState,
            customTitle: original.customTitle,
            customSymbolName: original.customSymbolName
        )
        // Directly under the original, unless it was a tile — a tile has no position in the
        // list to be under, so the copy opens where any new tab does.
        let index = kind == original.kind
            ? list.indexInSection(of: id).map { $0 + 1 }
            : openIndex(for: kind)
        persistAll(list.insert(copy, at: index))
        registerUndo("Duplicate Tab") { $0.closeTab(copy.id) }
        activateTab(copy.id)
        return copy.id
    }

    // MARK: - Rename and Change Icon (§3.4a)

    /// Names a tab, or — with nil or a blank string — gives it back to the page.
    ///
    /// Blank is normalised to nil rather than stored, because `""` and nil would look the
    /// same in the sidebar and behave differently forever after: a stored empty string
    /// would keep overriding the page's title with nothing.
    ///
    /// So is the page's own title, and for the field on §3.4's row rather than for the
    /// dialog: that field opens on the name the row is showing, so a user who opens it and
    /// changes nothing would otherwise freeze today's title onto the tab for good.
    func renameTab(_ id: UUID, to name: String?) {
        guard var tab = list.tab(id) else { return }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let own = (trimmed?.isEmpty ?? true) || trimmed == tab.title
        let next = own ? nil : trimmed
        guard next != tab.customTitle else { return }
        let previous = tab.customTitle
        tab.customTitle = next
        write(tab)
        registerUndo("Rename Tab") { $0.renameTab(id, to: previous) }
        notifyChange()
    }

    /// Gives a tab an icon of its own, or — with nil — gives it back to the site.
    ///
    /// The name is not validated here and cannot usefully be: `NSImage(systemSymbolName:)`
    /// is the only thing that knows whether a symbol exists, it lives in AppKit, and the
    /// callers pick from a curated list anyway (`TabMenu.symbols`). What this does promise
    /// is that an empty string never reaches the column — nil is the way back to the
    /// favicon, and there is exactly one of it.
    func setIcon(_ symbolName: String?, forTab id: UUID) {
        guard var tab = list.tab(id) else { return }
        let next = (symbolName?.isEmpty ?? true) ? nil : symbolName
        guard next != tab.customSymbolName else { return }
        let previous = tab.customSymbolName
        tab.customSymbolName = next
        write(tab)
        registerUndo("Change Icon") { $0.setIcon(previous, forTab: id) }
        notifyChange()
    }

    // MARK: - Mute (§3.4a)

    func isMuted(_ id: UUID) -> Bool { mutedTabIDs.contains(id) }

    /// Silences the tab's media, or lets it speak again.
    ///
    /// The set is the truth and the controller is told; a cold tab has no controller to
    /// tell and is caught on the way back up by `ensureController`. Not undoable — every
    /// other verb in this file changes something you would have to hunt for afterwards,
    /// and this one is a toggle sitting on the row it belongs to.
    func setMuted(_ muted: Bool, tab id: UUID) {
        guard list.tab(id) != nil, muted != mutedTabIDs.contains(id) else { return }
        if muted { mutedTabIDs.insert(id) } else { mutedTabIDs.remove(id) }
        controllers[id]?.isMuted = muted
        notifyChange()
    }

    // MARK: - From the keyboard (§20.2)

    /// The folders of the front window's Space, in the order the column draws
    /// them: the kept tier's, then the day's.
    var foldersInActiveSpace: [TabGroup] {
        [TabKind.pinned, .today].flatMap { slots(inTier: $0, inWindow: keyWindowID) }.compactMap { slot in
            guard case let .group(group, _) = slot else { return nil }
            return group
        }
    }

    /// §3.4a's folder submenu for `id`, on its own, for Move to Folder…. Nil
    /// for a tile, which §3.3's grid keeps out of folders.
    func folderMenu(forTab id: UUID) -> NSMenu? {
        guard let tab = list.tab(id), tab.kind != .essential else { return nil }
        let current = tab.groupID.flatMap { list.group($0) }
        return TabMenu.folderMenu(
            current: current,
            others: foldersInActiveSpace.filter { $0.id != current?.id },
            actions: tabMenuActions(for: id)
        )
    }

    /// New Folder: around the tab in front, as the menu's New Folder is
    /// around its tab, or empty when there is none or it is a tile.
    func newFolder(around id: UUID?) {
        createGroup(name: Self.untitledGroupName, containing: id.map { [$0] } ?? [])
    }

    /// Window ▸ Mute All Tabs: every tab that is awake, which is every tab that
    /// can make a sound. A cold tab wakes up unmuted, for the reason a mute
    /// does not survive a relaunch — it answers the noise happening now.
    func muteAllTabs() {
        let awake = Set(controllers.filter { $0.value.webView != nil }.keys).subtracting(mutedTabIDs)
        guard !awake.isEmpty else { return }
        mutedTabIDs.formUnion(awake)
        for id in awake { controllers[id]?.isMuted = true }
        notifyChange()
    }

    func unmuteAllTabs() {
        guard !mutedTabIDs.isEmpty else { return }
        for id in mutedTabIDs { controllers[id]?.isMuted = false }
        mutedTabIDs.removeAll()
        notifyChange()
    }

    var canMuteAllTabs: Bool {
        controllers.contains { $0.value.webView != nil && !mutedTabIDs.contains($0.key) }
    }

    // MARK: - The menu

    /// §3.4a's verbs, bound to one tab.
    ///
    /// One binding for all three surfaces — §3.4's rows, §3.3's tiles and §4's top-bar
    /// strip. Each of them knows a different thing about a tab (a row index, a grid slot, a
    /// scroll position) and none of them knows anything about these verbs, so the menu is
    /// handed the same closure set wherever it is summoned from. Three bindings would be
    /// three chances for one surface's Duplicate to quietly mean something else.
    ///
    /// Every closure carries a `UUID` and is weak on the session: the menu is modal and
    /// outlives nothing, but it is the menu holding these and a window can close under it.
    func tabMenuActions(for id: UUID) -> TabMenu.Actions {
        TabMenu.Actions(
            // Nil rather than a closure that refuses: §5.6's window has no
            // tier to keep anything in, so the item is left out of the menu.
            pin: allowsPinning ? { [weak self] in self?.pinTab(id) } : nil,
            unpin: allowsPinning ? { [weak self] in self?.unpinTab(id) } : nil,
            setGroup: { [weak self] group in self?.moveTab(id, toGroup: group) },
            newGroup: { [weak self] in
                self?.createGroup(name: BrowserSession.untitledGroupName, containing: [id])
            },
            duplicate: { [weak self] in self?.duplicateTab(id) },
            rename: { [weak self] name in self?.renameTab(id, to: name) },
            setIcon: { [weak self] symbol in self?.setIcon(symbol, forTab: id) },
            setMuted: { [weak self] muted in self?.setMuted(muted, tab: id) },
            keepAwake: { [weak self] in self?.keepAwakeMenu(forTab: id) },
            close: { [weak self] in self?.closeTab(id) },
            split: canSplit(id, withCurrent: activeTabID)
                ? { [weak self] in
                    guard let self, let current = activeTabID else { return }
                    makeSplit(with: id, beside: current)
                } : nil
        )
    }

    /// §3.4b's folder verbs, bound to one folder. Same shape and the same reasons: the menu is
    /// modal and outlives nothing, but it is the menu holding these and a window can
    /// close under it.
    ///
    /// Renaming is here for §4's bar, which has no row to type on and asks in a dialog.
    /// The column never reaches it: it passes its own field to `GroupMenu.build`.
    func groupMenuActions(for id: UUID) -> GroupMenu.Actions {
        GroupMenu.Actions(
            rename: { [weak self] name in self?.renameGroup(id, to: name) },
            setIcon: { [weak self] symbol in self?.setIcon(symbol, forGroup: id) },
            setSaved: allowsPinning ? { [weak self] saved in self?.setGroupSaved(saved, group: id) } : nil,
            ungroup: { [weak self] in self?.ungroup(id) },
            close: { [weak self] in self?.closeGroup(id) },
            copyLinks: members(ofGroup: id).contains { $0.url != Self.blankPage }
                ? { [weak self] markdown in self?.copyLinks(ofGroup: id, asMarkdown: markdown) } : nil,
            pasteLinks: { [weak self] in self?.pasteLinks(intoGroup: id) },
            agent: ControlService.current?.menuActions(forFolder: id)
        )
    }

    /// What a folder is called before anybody has called it anything.
    ///
    /// It is never left on screen in the ordinary case — the row opens its name field
    /// the moment it appears, so the first keystroke replaces this. It is what the
    /// folder keeps if the field is dismissed with Escape, and a folder with a name
    /// nobody chose still beats one with no name at all: an empty row cannot be told
    /// from any other.
    static let untitledGroupName = String(localized: "New Folder")

    /// §3.4b's tier's former name, given to the folder that gathers the rows
    /// the tier once held loose — see `enfoldLooseSavedTabs`.
    static let legacySavedGroupName = String(localized: "Saved")
}
