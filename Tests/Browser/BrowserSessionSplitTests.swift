//
//  BrowserSessionSplitTests.swift
//  LunaTests
//
//  §10's splits as the session holds them: made, focused, swapped, separated and
//  closed, in memory and on disk, and every pane kept awake while it is on screen.
//

import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class BrowserSessionSplitTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testMakingASplitPutsTheNewTabBesideTheCurrentOneAndFocusesIt() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])

        let split = try XCTUnwrap(session.makeSplit(with: rows[2], beside: rows[0]))

        XCTAssertEqual(split.tabIDs, [rows[0], rows[2]])
        XCTAssertEqual(session.split(containing: rows[0])?.id, split.id)
        XCTAssertEqual(session.split(containing: rows[2])?.id, split.id)
        XCTAssertNil(session.split(containing: rows[1]))
        XCTAssertEqual(session.activeTabID, rows[2])
    }

    func testATabCannotBeSplitWithItself() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 1)
        XCTAssertNil(session.makeSplit(with: rows[0], beside: rows[0]))
        XCTAssertTrue(session.splits.isEmpty)
    }

    /// The seam everything else rides on: find, zoom, ⌘L and Luna Control read `activeTabID`.
    func testFocusFollowsTheClickedPane() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        session.makeSplit(with: rows[1], beside: rows[0])

        session.focusPane(tabID: rows[0])
        XCTAssertEqual(session.activeTabID, rows[0])
        session.focusPane(tabID: rows[1])
        XCTAssertEqual(session.activeTabID, rows[1])
    }

    func testFocusingATabOutsideAnySplitDoesNothing() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        session.focusPane(tabID: rows[1])
        XCTAssertEqual(session.activeTabID, rows[0])
    }

    /// §19.2: a pane beside the focused one is on screen, so it must never be put to sleep.
    func testEveryPaneOfTheSplitOnScreenIsVisible() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        session.makeSplit(with: rows[1], beside: rows[0])

        XCTAssertEqual(session.visibleTabIDs, [rows[0], rows[1]])
        XCTAssertEqual(session.visibleTabIDs(inWindow: session.keyWindowID), [rows[0], rows[1]])

        session.activateTab(rows[2])
        XCTAssertEqual(session.visibleTabIDs, [rows[2]], "a split no longer on screen was still kept awake")
    }

    func testSwappingReversesThePanesAndTheirShares() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        session.setFractions([0.3, 0.7], of: split.id)

        session.swapPanes(of: split.id)

        let swapped = try XCTUnwrap(session.split(containing: rows[0]))
        XCTAssertEqual(swapped.tabIDs, [rows[1], rows[0]])
        XCTAssertEqual(swapped.fractions, [0.7, 0.3])
    }

    func testSeparatingKeepsBothTabsAndForgetsTheSplit() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))

        session.separate(split.id)

        XCTAssertTrue(session.splits.isEmpty)
        XCTAssertEqual(Set(session.tabs.map(\.id)), Set(rows))
        XCTAssertEqual(session.activeTabID, rows[1], "separating moved the selection")
        await session.persist()
        let stored = try await session.store.splits(inSpace: try XCTUnwrap(session.spaces.first).id)
        XCTAssertTrue(stored.isEmpty)
    }

    /// Close pane: its tab closes and the other becomes a normal tab, shown.
    func testClosingAPaneDissolvesTheSplitAndShowsTheOther() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        session.makeSplit(with: rows[2], beside: rows[0])

        session.closePane(tabID: rows[2])

        XCTAssertNil(session.tab(rows[2]))
        XCTAssertTrue(session.splits.isEmpty)
        XCTAssertEqual(session.activeTabID, rows[0])
    }

    /// `⌘W` closes the focused pane only, and the selection stays in the split's place.
    func testClosingTheFocusedTabGoesToTheOtherPane() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        session.makeSplit(with: rows[2], beside: rows[0])
        session.focusPane(tabID: rows[0])

        session.closeTab(rows[0])

        XCTAssertTrue(session.splits.isEmpty)
        XCTAssertEqual(session.activeTabID, rows[2], "the selection went to the row below, not the other pane")
    }

    func testMovingAPaneToAnotherSpaceDissolvesTheSplit() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        session.makeSplit(with: rows[1], beside: rows[0])
        let other = try await session.createSpace(name: "Other")

        session.moveTab(rows[1], toSpace: other.id)

        XCTAssertTrue(session.splits.isEmpty)
        await session.persist()
        let stored = try await session.store.splits(inSpace: try XCTUnwrap(session.spaces.first).id)
        XCTAssertTrue(stored.isEmpty)
    }

    /// A tab is in one split at most: joining a second takes it out of the first.
    func testATabJoiningAnotherSplitLeavesItsFirst() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        session.makeSplit(with: rows[1], beside: rows[0])

        session.makeSplit(with: rows[2], beside: rows[1])

        XCTAssertEqual(session.splits.map(\.tabIDs), [[rows[1], rows[2]]])
    }

    func testSplitsSurviveARestore() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        session.setFractions([0.4, 0.6], of: split.id)
        await session.persist()

        let again = try await makeSession()

        let restored = try XCTUnwrap(again.split(containing: rows[0]))
        XCTAssertEqual(restored.id, split.id)
        XCTAssertEqual(restored.tabIDs, [rows[0], rows[1]])
        XCTAssertEqual(restored.fractions[0], 0.4, accuracy: 1e-9)
    }

    // MARK: - The tab menu

    func testTheTabMenuOffersSplitWithTheCurrentTabAndMakesIt() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let tab = try XCTUnwrap(session.tab(rows[1]))

        let menu = TabMenu.build(for: tab, isMuted: false, actions: session.tabMenuActions(for: rows[1]))
        let item = try XCTUnwrap(menu.items.first { $0.title.hasSuffix("Split with Current Tab") })
        let duplicate = try XCTUnwrap(menu.items.firstIndex { $0.title.hasSuffix("Duplicate") })
        XCTAssertEqual(menu.index(of: item), duplicate + 1, "Split is not beside Duplicate")

        session.tabMenuActions(for: rows[1]).split?()

        XCTAssertEqual(session.split(containing: rows[0])?.tabIDs, [rows[0], rows[1]])
        XCTAssertEqual(session.activeTabID, rows[1])
    }

    func testTheTabMenuLeavesSplitOutWhereItWouldDoNothing() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        XCTAssertNil(session.tabMenuActions(for: rows[1]).split, "offered with no tab on screen")
        session.activateTab(rows[0])
        XCTAssertNil(session.tabMenuActions(for: rows[0]).split, "offered to split a tab with itself")
        session.makeSplit(with: rows[1], beside: rows[0])
        XCTAssertNil(session.tabMenuActions(for: rows[0]).split, "offered to split two panes already together")
    }

    // MARK: - Helpers

    private func seed(_ session: BrowserSession, count: Int) throws -> [UUID] {
        let space = try XCTUnwrap(session.spaces.first)
        let tabs = (0 ..< count).map {
            Tab(spaceID: space.id, kind: .today, url: URL(string: "https://example.com/page-\($0)")!, order: $0)
        }
        for tab in tabs { session.persistAll(session.list.insert(tab)) }
        return tabs.map(\.id)
    }

    private func makeSession() async throws -> BrowserSession {
        try await BrowserSession.restored(store: BrowserStore(path: directory.appending(path: "luna.sqlite")))
    }
}
