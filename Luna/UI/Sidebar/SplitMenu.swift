//
//  SplitMenu.swift
//  Luna
//
//  §10.3's right-click on a split's sidebar row: the verbs that act on the
//  whole split. A pane's own tab menu is still on its pane bar's tab; this is
//  the menu for the row, which is the split.
//

import AppKit
import BrowserKit

@MainActor
enum SplitMenu {

    /// Bound to one split by `BrowserSession.splitMenuActions(for:)`.
    struct Actions {
        var separate: () -> Void
        var swap: () -> Void
        var closeAll: () -> Void
        /// Every other Space, and the move into it.
        var spaces: [(space: Space, move: () -> Void)]
    }

    static func build(actions: Actions) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(SidebarMenu.glyphItem(String(localized: "Separate"), symbol: "rectangle.split.2x1", action: actions.separate))
        menu.addItem(SidebarMenu.glyphItem(String(localized: "Swap Panes"), symbol: "arrow.left.arrow.right", action: actions.swap))
        if !actions.spaces.isEmpty {
            menu.addItem(.separator())
            let parent = NSMenuItem(title: String(localized: "Move to Space"), action: nil, keyEquivalent: "")
            parent.attributedTitle = SidebarMenu.label(symbol: "square.on.square", title: parent.title)
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            for (space, move) in actions.spaces {
                submenu.addItem(SidebarMenu.glyphItem(space.name, symbol: space.symbolName, action: move))
            }
            parent.submenu = submenu
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        menu.addItem(SidebarMenu.glyphItem(String(localized: "Close All"), symbol: "xmark", action: actions.closeAll))
        return menu
    }
}
