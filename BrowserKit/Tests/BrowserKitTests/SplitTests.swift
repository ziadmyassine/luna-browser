@testable import BrowserKit
import Foundation
import GRDB
import Testing

/// A split's own rules, with no database: how many panes, how the width is shared, and
/// what is left when a pane goes.
@Suite("Split model (§10.1)")
struct SplitModelTests {

    private let space = UUID()
    private let tabs = (0..<5).map { _ in UUID() }

    @Test func noFractionsMeansAnEvenSplit() throws {
        let split = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2])))
        #expect(split.fractions == [0.5, 0.5])
        #expect(split.axis == .horizontal)
    }

    @Test func fractionsAreScaledToSumToOne() throws {
        let split = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2]), fractions: [1, 3]))
        #expect(split.fractions == [0.25, 0.75])
    }

    /// A count that does not match, or a share that is not a width, cannot be repaired
    /// pane by pane, so the whole split falls back to even.
    @Test func fractionsThatCannotBeWidthsFallBackToEven() throws {
        let mismatched = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2]), fractions: [1, 1, 1]))
        #expect(mismatched.fractions == [0.5, 0.5])
        let negative = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2]), fractions: [-1, 2]))
        #expect(negative.fractions == [0.5, 0.5])
        let zero = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2]), fractions: [0, 1]))
        #expect(zero.fractions == [0.5, 0.5])
        let notANumber = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2]), fractions: [.nan, 1]))
        #expect(notANumber.fractions == [0.5, 0.5])
    }

    @Test func moreThanFourPanesKeepsTheFirstFour() throws {
        let split = try #require(Split(spaceID: space, tabIDs: tabs, fractions: [1, 1, 1, 1, 4]))
        #expect(split.tabIDs == Array(tabs[0..<4]))
        #expect(split.fractions == [0.25, 0.25, 0.25, 0.25])
    }

    @Test func fewerThanTwoPanesIsNoSplit() {
        #expect(Split(spaceID: space, tabIDs: [tabs[0]]) == nil)
        #expect(Split(spaceID: space, tabIDs: []) == nil)
    }

    /// A tab is shown in one place, so it cannot be two panes of one split either.
    @Test func aTabIsOnePaneAtMost() throws {
        #expect(Split(spaceID: space, tabIDs: [tabs[0], tabs[0]]) == nil)
        let split = try #require(Split(spaceID: space, tabIDs: [tabs[0], tabs[1], tabs[0]], fractions: [1, 1, 2]))
        #expect(split.tabIDs == [tabs[0], tabs[1]])
        #expect(split.fractions == [0.5, 0.5])
    }

    /// The panes that stay keep their proportions to each other.
    @Test func removingAPaneSharesItsWidthOut() throws {
        let split = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<3]), fractions: [0.5, 0.25, 0.25]))
        let rest = try #require(split.removing(tabs[0]))
        #expect(rest.id == split.id)
        #expect(rest.tabIDs == [tabs[1], tabs[2]])
        #expect(rest.fractions == [0.5, 0.5])
        #expect(split.removing(tabs[4]) == split)
    }

    @Test func removingFromTwoPanesDissolves() throws {
        let split = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<2])))
        #expect(split.removing(tabs[1]) == nil)
    }

    /// A tab is in one split at most: the split that claims it takes it from any other.
    @Test func aSplitGivesUpTheTabsAnotherClaims() throws {
        let older = try #require(Split(spaceID: space, tabIDs: Array(tabs[0..<3])))
        let partial = try #require(Split(spaceID: space, tabIDs: [tabs[2], tabs[3]]))
        #expect(older.yielding(to: partial)?.tabIDs == [tabs[0], tabs[1]])
        let total = try #require(Split(spaceID: space, tabIDs: [tabs[0], tabs[1]]))
        #expect(older.yielding(to: total) == nil)
    }
}

/// `v21`'s `splits` table.
@Suite("Split store (§10.4)")
struct SplitStoreTests {

    @Test func theMigrationMakesTheTable() async throws {
        let path = temporaryDatabasePath()
        _ = try BrowserStore(path: path)
        let exists = try await DatabaseQueue(path: path.path).read { try $0.tableExists("splits") }
        #expect(exists)
    }

    /// A database from before splits opens and gains the table without losing a tab.
    @Test func aV20DatabaseMigrates() async throws {
        let path = temporaryDatabasePath()
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let space = Space(name: "Personal", symbolName: "moon", gradient: .defaultSpace)
        let tab = Tab(spaceID: space.id, url: URL(string: "https://example.com")!)
        do {
            let pool = try DatabasePool(path: path.path)
            try Schema.migrator().migrate(pool, upTo: "v20")
            try await pool.write { db in
                try space.insert(db)
                try tab.insert(db)
            }
            try pool.close()
        }
        let store = try BrowserStore(path: path)
        #expect(try await store.tabs(inSpace: space.id, includeArchived: false).map(\.id) == [tab.id])
        #expect(try await store.splits(inSpace: space.id).isEmpty)
    }

    @Test func aSplitRoundTrips() async throws {
        let (store, space, tabs) = try await storeWithTabs(3)
        let split = try #require(Split(spaceID: space, tabIDs: tabs, axis: .vertical, fractions: [2, 1, 1]))
        try await store.upsert(split)
        #expect(try await store.splits(inSpace: space) == [split])

        let reopened = try BrowserStore(path: URL(filePath: await store.pool.path))
        #expect(try await reopened.splits(inSpace: space) == [split])
    }

    @Test func deletingASplitKeepsItsTabs() async throws {
        let (store, space, tabs) = try await storeWithTabs(2)
        let split = try #require(Split(spaceID: space, tabIDs: tabs))
        try await store.upsert(split)
        try await store.deleteSplit(id: split.id)
        #expect(try await store.splits(inSpace: space).isEmpty)
        #expect(try await store.tabs(inSpace: space, includeArchived: false).count == 2)
    }

    @Test func deletingATabDissolvesATwoPaneSplit() async throws {
        let (store, space, tabs) = try await storeWithTabs(2)
        try await store.upsert(try #require(Split(spaceID: space, tabIDs: tabs)))
        try await store.delete(tabID: tabs[0])
        #expect(try await store.splits(inSpace: space).isEmpty)
        #expect(try await store.splitRowCount() == 0, "the dissolved split is still on disk")
        #expect(try await store.tabs(inSpace: space, includeArchived: false).map(\.id) == [tabs[1]])
    }

    @Test func deletingATabLeavesTheOtherPanes() async throws {
        let (store, space, tabs) = try await storeWithTabs(3)
        let split = try #require(Split(spaceID: space, tabIDs: tabs, fractions: [0.5, 0.25, 0.25]))
        try await store.upsert(split)
        try await store.delete(tabID: tabs[0])
        let rest = try #require(try await store.splits(inSpace: space).first)
        #expect(rest.id == split.id)
        #expect(rest.tabIDs == [tabs[1], tabs[2]])
        #expect(rest.fractions == [0.5, 0.5])
    }

    /// Closing a tab of the day archives it rather than deleting it, and a closed tab
    /// is not a pane.
    @Test func archivingATabTakesItOutOfItsSplit() async throws {
        let (store, space, tabs) = try await storeWithTabs(2)
        try await store.upsert(try #require(Split(spaceID: space, tabIDs: tabs)))
        var closed = try #require(try await store.tabs(inSpace: space, includeArchived: false).first { $0.id == tabs[0] })
        closed.archivedAt = Date()
        try await store.upsert(closed)
        #expect(try await store.splitRowCount() == 0)
    }

    /// A tab that went some other way than `delete(tabID:)` (sync applies remote
    /// deletes in SQL) is dropped on read rather than drawn as an empty pane.
    @Test func aPaneWhoseTabIsGoneIsDroppedOnRead() async throws {
        let (store, space, tabs) = try await storeWithTabs(3)
        try await store.upsert(try #require(Split(spaceID: space, tabIDs: tabs)))
        try await store.pool.write { db in try db.execute(sql: "DELETE FROM tabs WHERE id = ?", arguments: [tabs[2]]) }
        #expect(try await store.splits(inSpace: space).first?.tabIDs == [tabs[0], tabs[1]])
    }

    @Test func aNewSplitTakesItsTabsFromAnOlderOne() async throws {
        let (store, space, tabs) = try await storeWithTabs(3)
        let older = try #require(Split(spaceID: space, tabIDs: [tabs[0], tabs[1]]))
        try await store.upsert(older)
        let newer = try #require(Split(spaceID: space, tabIDs: [tabs[1], tabs[2]]))
        try await store.upsert(newer)
        #expect(try await store.splits(inSpace: space) == [newer])
    }

    @Test func deletingTheSpaceDeletesItsSplits() async throws {
        let (store, _, _) = try await storeWithTabs(0)
        let other = Space(name: "Work", symbolName: "hammer", gradient: .defaultSpace)
        try await store.upsert(other)
        let tabs = [Tab(spaceID: other.id, url: URL(string: "https://a.example")!),
                    Tab(spaceID: other.id, url: URL(string: "https://b.example")!)]
        for tab in tabs { try await store.upsert(tab) }
        try await store.upsert(try #require(Split(spaceID: other.id, tabIDs: tabs.map(\.id))))
        try await store.delete(spaceID: other.id)
        #expect(try await store.splitRowCount() == 0)
    }

    private func storeWithTabs(_ count: Int) async throws -> (BrowserStore, UUID, [UUID]) {
        let (store, space) = try await makeTemporaryStoreWithSpace()
        let tabs = (0..<count).map { index in
            Tab(spaceID: space, url: URL(string: "https://example.com/\(index)")!, order: index)
        }
        for tab in tabs { try await store.upsert(tab) }
        return (store, space, tabs.map(\.id))
    }
}

private extension BrowserStore {
    func splitRowCount() async throws -> Int {
        try await pool.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM splits") ?? 0 }
    }
}
