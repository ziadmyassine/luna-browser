//
//  TabListController+Splits.swift
//  Luna
//
//  §10.3's split row in the list: the view a split's row gets, which pane it
//  marks, where the hover pill stands on it, and its menu. Which row is a
//  split is `SidebarList`'s answer (`panes(at:)`); this is what the list does
//  with it.
//

import AppKit
import BrowserKit

extension TabListController {

    /// What a split row draws: each pane as its own tab row would, stepped in
    /// as far as the row's own tab, with the pane on screen marked.
    func splitModel(forRow row: Int) -> SidebarSplitRowModel? {
        guard let panes = list.panes(at: row), let anchor = list.tab(at: row) else { return nil }
        let own = tabContent(anchor)
        let contents = panes.map { pane in
            var content = tabContent(pane)
            content.indent = own.indent
            content.trailingInset = own.trailingInset
            return content
        }
        return SidebarSplitRowModel(panes: contents, focusedIndex: panes.firstIndex { $0.id == activeTabID } ?? 0)
    }

    /// The row view for a split, or nil for any other row.
    ///
    /// The closures resolve the row from the view when they fire, as
    /// `trailingTapped` does: the table moves a view between rows as tabs come
    /// and go, and an index captured here goes stale.
    func splitRow(forRow row: Int) -> SidebarSplitRow? {
        guard let model = splitModel(forRow: row) else { return nil }
        let view = table.makeView(withIdentifier: SidebarSplitRow.reuseIdentifier, owner: self)
            as? SidebarSplitRow ?? SidebarSplitRow()
        view.configure(model)
        view.isSelected = row == table.selectedRow
        view.onSelectPane = { [weak self, weak view] index in
            guard let self, let view, let panes = list.panes(at: table.row(for: view)),
                  panes.indices.contains(index) else { return }
            // ⌘ and ⇧ mark the row rather than focus a pane.
            let modifiers = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
            guard modifiers.isDisjoint(with: [.command, .shift]) else { return }
            onSelectPane?(panes[index].id)
        }
        view.onHoverPane = { [weak self] _ in self?.movePills() }
        return view
    }

    /// Where the hover pill stands over a split row: on the pane under the
    /// pointer, in the table's coordinates. Nil when the pointer is on no
    /// split, or on the pane the selected row already marks.
    ///
    /// The outer optional says whether the pointer is over a split row at all,
    /// so the caller knows not to place the pill on the whole row instead.
    func splitHoverBox() -> NSRect?? {
        guard let row = hoveredRow, row < table.numberOfRows, list.panes(at: row) != nil else { return nil }
        guard let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? SidebarSplitRow,
              let pane = view.hoveredPane else { return .some(nil) }
        if row == table.selectedRow, pane == view.model.focusedIndex { return .some(nil) }
        return table.convert(view.hoverPillBox(forPane: pane), from: view)
    }

    /// The split row's menu: Separate, Swap, Move to Space and Close All, all
    /// acting on the whole split.
    func splitMenu(forRow row: Int) -> NSMenu? {
        guard list.panes(at: row) != nil, let tab = list.tab(at: row),
              let actions = splitMenuActions?(tab.id) else { return nil }
        return SplitMenu.build(actions: actions)
    }
}
