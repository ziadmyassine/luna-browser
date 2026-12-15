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
        for existing in splits where existing.tabIDs.contains(where: split.contains) {
            replace(existing, with: existing.yielding(to: split))
        }
        splits.append(split)
        enqueue { store in try? await store.upsert(split) }
        activateTab(tabID)
        return split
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
