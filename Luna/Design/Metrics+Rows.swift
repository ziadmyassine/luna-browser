//
//  Metrics+Rows.swift
//  Luna
//
//  §3.4's rows, the measurements that do not fit in Metrics.swift, which is
//  at its length limit.
//

import Foundation

extension Tokens.Metric {

    /// How far a row's icon stands above the row's middle, so it is centred
    /// on the title's letters rather than on the title's line box, which
    /// keeps room under the letters for descenders. Measured from the pixels
    /// of a row at 2×: the capitals of "New Tab" centred 1.25 pt above the
    /// row's middle and a favicon on it, so a favicon or an emoji rises 1.
    /// An SF Symbol rises by this and by however far its ink sits below its
    /// box's middle (`SymbolInk`).
    static let rowIconLift: CGFloat = 1

    // MARK: - The tab card (approved mockup, option 3, 2026-12-18)

    /// The card beside the sidebar: as wide as a sidebar at its default
    /// width, so it reads as a row lifted out of the list.
    static let tabCardWidth = sidebarWidth.default
    /// How far the host line rises into the title's row, so the two read as
    /// one block: the mockup's host sits 12 pt under a 38 pt row's top edge.
    static let tabCardHostLift: CGFloat = 12
    /// Space above and below the rule over the status line.
    static let tabCardRuleGap: CGFloat = 4
}
