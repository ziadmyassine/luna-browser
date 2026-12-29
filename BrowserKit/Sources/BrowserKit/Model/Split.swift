import Foundation

// §10's split view: two to four tabs drawn side by side as one sidebar row. A file of its
// own because it carries rules the other models do not, and `Models.swift` is plain data.

/// Tabs shown together in one window (§10.1). Each pane is still a real `Tab` with its own
/// row and history (§10.3); the split only says which tabs, in what order, and how wide.
///
/// Every way of making one normalises it: the panes are distinct, there are at most
/// `paneCount.upperBound` of them, and `fractions` has one share per pane summing to 1.
/// Fewer than two panes is not a split, so the initialiser and every edit return nil there,
/// and the caller dissolves the row.
public struct Split: Identifiable, Sendable, Hashable, Codable {

    /// `.horizontal` lays the panes out side by side, `.vertical` stacks them.
    public enum Axis: String, Sendable, Hashable, Codable {
        case horizontal, vertical
    }

    public static let paneCount = 2...4

    public var id: UUID
    public var spaceID: UUID
    /// Reading order: left to right, or top to bottom.
    public var tabIDs: [UUID]
    public var axis: Axis
    /// Each pane's share of the window, in `tabIDs` order.
    public var fractions: [Double]

    /// Nil when fewer than two distinct tabs are given. Empty `fractions` means an even split.
    public init?(
        id: UUID = UUID(),
        spaceID: UUID,
        tabIDs: [UUID],
        axis: Axis = .horizontal,
        fractions: [Double] = []
    ) {
        self.id = id
        self.spaceID = spaceID
        self.tabIDs = tabIDs
        self.axis = axis
        self.fractions = fractions
        guard let normalised = normalised() else { return nil }
        self = normalised
    }
}

public extension Split {

    func contains(_ tabID: UUID) -> Bool { tabIDs.contains(tabID) }

    /// This split with its invariants restored, or nil when fewer than two panes are left.
    ///
    /// A duplicate tab keeps its first place. Shares that cannot be widths (a count that
    /// does not match, zero, negative, not finite) cannot be repaired one pane at a time,
    /// so the whole split falls back to even.
    func normalised() -> Split? {
        let shares: [Double?] = fractions.count == tabIDs.count ? fractions.map(Optional.some) : tabIDs.map { _ in nil }
        var seen = Set<UUID>()
        let panes = zip(tabIDs, shares)
            .filter { seen.insert($0.0).inserted }
            .prefix(Self.paneCount.upperBound)
        guard panes.count >= Self.paneCount.lowerBound else { return nil }

        var split = self
        split.tabIDs = panes.map { $0.0 }
        let given = panes.compactMap { $0.1 }.filter { $0.isFinite && $0 > 0 }
        if given.count == panes.count {
            let total = given.reduce(0, +)
            split.fractions = given.map { $0 / total }
        } else {
            split.fractions = Array(repeating: 1 / Double(panes.count), count: panes.count)
        }
        return split
    }

    /// The split without `tabID`'s pane, its width shared out among the rest in proportion.
    /// Nil when that leaves one pane: the split dissolves.
    func removing(_ tabID: UUID) -> Split? { keeping { $0 != tabID } }

    /// The split without the tabs `other` now holds, since a tab is in one split at most.
    func yielding(to other: Split) -> Split? { keeping { !other.contains($0) } }

    /// The split with only the panes `isKept` accepts, renormalised.
    func keeping(_ isKept: (UUID) -> Bool) -> Split? {
        var split = self
        if fractions.count == tabIDs.count {
            let panes = zip(tabIDs, fractions).filter { isKept($0.0) }
            split.tabIDs = panes.map { $0.0 }
            split.fractions = panes.map { $0.1 }
        } else {
            split.tabIDs = tabIDs.filter(isKept)
        }
        return split.normalised()
    }
}
