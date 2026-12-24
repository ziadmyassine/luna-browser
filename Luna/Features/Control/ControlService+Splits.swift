//
//  ControlService+Splits.swift
//  Luna
//
//  What `tabs_list` says of a tab in a §10 split. Nothing else here needs to know
//  about splits: the focused pane is `activeTabID`, so a call that names no tab
//  already lands on it.
//

import BrowserKit
import Foundation

extension ControlService {

    /// " (split with [n])", and ", focused" on the pane the window has selected in
    /// that Space, or "" for a tab in no split. The other pane goes by its number
    /// so the agent can name it in its next call.
    func splitNote(for tab: Tab, in session: BrowserSession) -> String {
        guard let split = session.split(containing: tab.id) else { return "" }
        let others = split.tabIDs.filter { $0 != tab.id }.map { "[\(number($0))]" }
        let focused = session.activeTabBySpace[split.spaceID] == tab.id ? ", focused" : ""
        return " (split with \(others.joined(separator: ", "))\(focused))"
    }
}
