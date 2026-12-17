//
//  BrowserSession+Splits.swift
//  Luna
//
//  §10's splits as the session holds them. `splits` is loaded once at restore and
//  written through to the store on every change; `Split` itself owns what a split may
//  hold, and the store takes a tab out of its split when the tab is archived or deleted.
//
//  Focus is not a new idea here. A split's focused pane is the window's `activeTabID`,
//  so find, zoom, ⌘L and Luna Control follow focus without knowing splits exist, and
//  selecting any pane's tab is selecting the split.
//

import BrowserKit
import Foundation

extension BrowserSession {

    // MARK: - Reading

    /// The split holding `tabID`, with any pane whose tab has since closed or left the
    /// Space taken out, or nil when that leaves fewer than two.
    ///
    /// Filtered on read rather than kept in step by every verb that can take a tab away
    /// (close others, close a folder, delete a Space): the store already releases those
    /// panes on disk, and the next launch loads what it left.
    func split(containing tabID: UUID?) -> Split? {
        guard let tabID, let split = splits.first(where: { $0.contains(tabID) }) else { return nil }
        return split.keeping { list.tab($0)?.spaceID == split.spaceID }
    }

    /// What `window` has on screen: its selected tab, and the other panes of that tab's split.
    func visibleTabIDs(inWindow window: UUID) -> Set<UUID> {
        guard let active = activeTabID(inWindow: window) else { return [] }
        return Set(split(containing: active)?.tabIDs ?? [active])
    }

    // MARK: - Making and unmaking

    /// Whether the tab menu offers to put `tabID` beside `current`: two different tabs
    /// of one Space, not already together, and neither a §3.3 tile, which is a place
    /// rather than a page.
    func canSplit(_ tabID: UUID, withCurrent current: UUID?) -> Bool {
        guard let current, current != tabID, let tab = list.tab(tabID), let other = list.tab(current),
              tab.spaceID == other.spaceID, tab.kind != .essential, other.kind != .essential else { return false }
        return split(containing: current)?.contains(tabID) != true
    }

    /// Puts `tabID` beside `other`, to its right, and focuses it. A tab already in a split
    /// leaves it, since a tab is in one at most. Nil when the two are the same tab, either
    /// is gone, or they are in different Spaces.
    @discardableResult
    func makeSplit(with tabID: UUID, beside other: UUID) -> Split? {
        guard let tab = list.tab(tabID), let left = list.tab(other), tab.spaceID == left.spaceID,
              let split = Split(spaceID: tab.spaceID, tabIDs: [other, tabID]) else { return nil }
        place(split)
        activateTab(tabID)
        return split
    }

    /// The same, with `tabID` on one named side of `other`: before it (left, or above)
    /// or after it, and the panes side by side or stacked. For a tab dropped on an
    /// edge of the page (`SplitDropZone`).
    @discardableResult
    func makeSplit(with tabID: UUID, beside other: UUID, axis: Split.Axis, first: Bool) -> Split? {
        guard let made = makeSplit(with: tabID, beside: other) else { return nil }
        var placed = made
        placed.axis = axis
        if first {
            placed.tabIDs.reverse()
            placed.fractions.reverse()
        }
        guard placed != made else { return made }
        replace(made, with: placed)
        notifyChange()
        return placed
    }

    /// ⌥-click on a row: `tabID` beside the tab `window` is showing, when the two
    /// may go together (`canSplit`).
    func splitWithCurrent(_ tabID: UUID, inWindow window: UUID) {
        guard let current = activeTabID(inWindow: window), canSplit(tabID, withCurrent: current) else { return }
        makeSplit(with: tabID, beside: current)
    }

    /// §10.2's ⌥-click on a link in `tabID`: the link loads in the split's other
    /// pane, or opens as a new tab that makes a split with `tabID`. False when
    /// `tabID` cannot be in a split (a §3.3 tile), and the click is an ordinary one.
    func openBeside(_ url: URL, from tabID: UUID) -> Bool {
        if let split = split(containing: tabID), let other = split.tabIDs.first(where: { $0 != tabID }) {
            guard let controller = controller(for: other) else { return false }
            controller.load(url)
            return true
        }
        guard let tab = list.tab(tabID), tab.kind != .essential else { return false }
        _ = adoptPopup(from: tabID, url: url, configuration: nil)
        guard let child = activeTabBySpace[tab.spaceID], child != tabID else { return true }
        makeSplit(with: child, beside: tabID)
        return true
    }

    /// Moves every pane to `spaceID` and keeps them together there, since a split
    /// moves between Spaces as one unit. `moveTab` lets each pane go as it leaves,
    /// so the split is put back under its own id once they have all arrived.
    func moveSplit(_ splitID: UUID, toSpace spaceID: UUID) {
        guard let split = splits.first(where: { $0.id == splitID }), split.spaceID != spaceID,
              space(spaceID) != nil else { return }
        undoManager.beginUndoGrouping()
        registerSplitStep(split, then: nil)
        for id in split.tabIDs { moveTab(id, toSpace: spaceID) }
        var moved = split
        moved.spaceID = spaceID
        if split.tabIDs.allSatisfy({ list.tab($0)?.spaceID == spaceID }), let kept = moved.normalised() {
            place(kept)
            registerSplitStep(nil, then: kept)
            notifyChange()
        }
        undoManager.endUndoGrouping()
        undoManager.setActionName(String(localized: "Move Split"))
    }

    /// The menu on a split's sidebar row (§10.3), bound to that split.
    func splitMenuActions(for splitID: UUID) -> SplitMenu.Actions? {
        guard let split = splits.first(where: { $0.id == splitID }) else { return nil }
        let elsewhere = spaces.filter { $0.id != split.spaceID }
        return SplitMenu.Actions(
            separate: { [weak self] in self?.separate(splitID) },
            swap: { [weak self] in self?.swapPanes(of: splitID) },
            closeAll: { [weak self] in
                guard let self, let current = splits.first(where: { $0.id == splitID }) else { return }
                undoManager.beginUndoGrouping()
                registerSplitStep(current, then: nil)
                closeTabs(current.tabIDs, named: String(localized: "Close Split"))
                undoManager.endUndoGrouping()
                undoManager.setActionName(String(localized: "Close Split"))
            },
            spaces: elsewhere.map { space in
                (space, { [weak self] in self?.moveSplit(splitID, toSpace: space.id) })
            }
        )
    }

    /// Separate: both tabs stay, as ordinary rows, and the focused one stays on screen.
    func separate(_ splitID: UUID) {
        guard let split = splits.first(where: { $0.id == splitID }) else { return }
        replace(split, with: nil)
        notifyChange()
    }

    /// Close pane: its tab closes and the selection moves to a pane that is left.
    func closePane(tabID: UUID) {
        closeTab(tabID)
    }

    // MARK: - Editing

    /// Moves `activeTabID` to `tabID`'s pane. A tab outside any split is not a pane, so
    /// this leaves the selection alone there.
    func focusPane(tabID: UUID) {
        guard split(containing: tabID) != nil, activeTabID != tabID else { return }
        activateTab(tabID)
    }

    /// `focusPane(tabID:)` for a click in `window`, which may not be the front one yet.
    func focusPane(tabID: UUID, inWindow window: UUID) {
        guard split(containing: tabID) != nil, activeTabID(inWindow: window) != tabID else { return }
        activateTab(tabID, inWindow: window)
    }

    /// Reverses the panes, each keeping its own width.
    func swapPanes(of splitID: UUID) {
        guard let original = splits.first(where: { $0.id == splitID }) else { return }
        var split = original
        split.tabIDs.reverse()
        split.fractions.reverse()
        replace(original, with: split)
        notifyChange()
    }

    /// A divider let go of. No `notifyChange`: the view that was dragged already shows it.
    func setFractions(_ fractions: [Double], of splitID: UUID) {
        guard var split = splits.first(where: { $0.id == splitID }) else { return }
        let original = split
        split.fractions = fractions
        replace(original, with: split.normalised())
    }

    /// Takes `tabID` out of its split, in memory and on disk, and returns the pane that
    /// takes its place on screen: the one after it, else the one before. Nil when it was
    /// in no split. For a tab that is closing or leaving the Space.
    @discardableResult
    func releaseFromSplit(_ tabID: UUID) -> UUID? {
        guard let split = splits.first(where: { $0.contains(tabID) }),
              let index = split.tabIDs.firstIndex(of: tabID) else { return nil }
        let others = split.tabIDs.filter { $0 != tabID }
        replace(split, with: split.removing(tabID))
        return others[min(index, others.count - 1)]
    }

    /// Puts `split` in the session and the store, taking its tabs out of any other split.
    private func place(_ split: Split) {
        for existing in splits where existing.id != split.id && existing.tabIDs.contains(where: split.contains) {
            replace(existing, with: existing.yielding(to: split))
        }
        splits.removeAll { $0.id == split.id }
        splits.append(split)
        enqueue { store in try? await store.upsert(split) }
    }

    /// One step of a split's undo, registered either side of the tab moves a gesture makes.
    /// The tabs' own undo puts each one back but cannot know they were a split, so this
    /// puts `now` back once they are there, and leaves the other list a step that puts
    /// `later` back. Registered as (original, nil) before the moves and (nil, result) after
    /// them, ⌘Z ends on the split as it was and ⇧⌘Z on it as it became, however often.
    private func registerSplitStep(_ now: Split?, then later: Split?) {
        undoManager.registerUndo(withTarget: self) { session in
            MainActor.assumeIsolated {
                if let now, now.tabIDs.allSatisfy({ session.list.tab($0)?.spaceID == now.spaceID }) {
                    session.place(now)
                    session.notifyChange()
                }
                session.registerSplitStep(later, then: now)
            }
        }
    }

    /// Swaps `old` for `new` in memory and in the store; nil dissolves it.
    private func replace(_ old: Split, with new: Split?) {
        if let new, let index = splits.firstIndex(where: { $0.id == old.id }) {
            splits[index] = new
            enqueue { store in try? await store.upsert(new) }
        } else {
            splits.removeAll { $0.id == old.id }
            let id = old.id
            enqueue { store in try? await store.deleteSplit(id: id) }
        }
    }
}
