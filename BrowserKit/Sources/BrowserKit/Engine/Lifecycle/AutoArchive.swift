import Foundation

/// §6.3's two sweeps, as pure functions over `Tab` values.
///
/// Both are one-liners with an exemption list, which is exactly why they are
/// here and not inlined: the exemptions are the part that silently rots. A
/// pinned tab that auto-archives is a user's bookmark bar emptying itself
/// overnight.
public enum AutoArchive {

    /// How long Luna keeps an archived tab's row, title, URL, favicon and
    /// snapshot before deleting it (§6.3).
    public static let retention: TimeInterval = 30 * 24 * 60 * 60

    /// The user-settable thresholds. `never` is 0 hours.
    public static let choices: [Double] = [6, 12, 24, 7 * 24, 30 * 24, 0]
    /// Never: a tab stays open until the user closes it. Arc's 12 hours put
    /// tabs away that were still wanted, and a browser that cleans up on its
    /// own is something to switch on rather than something to find out about.
    public static let defaultHours: Double = 0

    /// Whether closing this tab leaves anything worth keeping.
    ///
    /// Luna's own pages do not. `luna://archive` and the error pages are chrome
    /// that happens to live in a tab: there is nothing to come back to. The
    /// shelf itself is `luna://archive`, so without this, glancing at the
    /// archive and closing it files a row about the glance — the panel that
    /// answers "what did I close" filling with the act of asking.
    ///
    /// It is an exemption and it lives with the other exemptions, because it
    /// rots the same way: the sweep and `closeTab` both archive, and a third
    /// caller would have to remember this on its own.
    public static func isWorthArchiving(_ tab: Tab) -> Bool {
        tab.url.scheme != InternalPages.scheme
    }

    /// Today tabs untouched for longer than `hours`.
    ///
    /// Exempt: pinned and Essentials (`.pinned`, `.essential` — §6.3 calls
    /// the latter Favorites), anything already archived, Luna's own pages (see
    /// `isWorthArchiving`), and every tab on screen in any window, however long
    /// ago it was last marked active: a window behind the front one, and each pane
    /// of a split, is still being looked at. Also anything in `activity` that
    /// `TabActivity.mustStayOpen` says to keep — the rule hibernation uses —
    /// and a tab kept awake, asleep or not: the user said they want it.
    public static func idleTabs(
        _ tabs: [Tab],
        now: Date,
        hours: Double,
        excluding visible: Set<UUID> = [],
        activity: [TabActivity] = []
    ) -> [UUID] {
        guard hours > 0 else { return [] }  // "never"
        let cutoff = now.addingTimeInterval(-hours * 60 * 60)
        let kept = Set(activity.filter(\.mustStayOpen).map(\.id))
        return tabs
            .filter { $0.kind == .today && $0.archivedAt == nil }
            .filter { !visible.contains($0.id) && !kept.contains($0.id) && $0.lastActiveAt <= cutoff }
            .filter { $0.keepAwake?.holds(at: now) != true }
            .filter(isWorthArchiving)
            .map(\.id)
    }

    /// Archived tabs past their 30 days. Their snapshots go with them.
    public static func expired(_ archived: [Tab], now: Date, retention: TimeInterval = retention) -> [UUID] {
        let cutoff = now.addingTimeInterval(-retention)
        return archived.compactMap { tab in
            guard let archivedAt = tab.archivedAt, archivedAt <= cutoff else { return nil }
            return tab.id
        }
    }
}
