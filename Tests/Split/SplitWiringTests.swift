//
//  SplitWiringTests.swift
//  LunaTests
//
//  §10 joined up: each pane's bar reads and acts on its own tab, a drop on an
//  edge of the page lands the tab on that side, ⌥-click on a row splits with
//  the tab on screen, and the split row's menu moves the split as one unit.
//

import AppKit
import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class SplitWiringTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-split-wiring-\(UUID().uuidString)")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Pane bars

    func testABarReadsTheLiveStateOverTheStoredTab() {
        let tab = Tab(spaceID: UUID(), kind: .today, url: URL(string: "https://stored.example")!, title: "Stored")
        var state = TabState()
        state.url = URL(string: "https://live.example")
        state.title = ""
        state.canGoBack = true
        state.isLoading = true
        state.progress = 0.4

        let model = PaneBarModel(state: state, tab: tab, isFocused: false)

        XCTAssertEqual(model.url, state.url)
        XCTAssertEqual(model.title, "Stored", "an empty live title should fall back to the stored one")
        XCTAssertTrue(model.canGoBack)
        XCTAssertFalse(model.canGoForward)
        XCTAssertTrue(model.isLoading)
        XCTAssertEqual(model.progress, 0.4)
        XCTAssertFalse(model.isFocused)
        XCTAssertEqual(PaneBarModel(state: nil, tab: tab, isFocused: true).url, tab.url)
    }

    func testEachPaneGetsABarForItsOwnTabAndOnlyTheFocusedOneIsAtFullInk() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        let (content, bars) = show(split, in: session)

        XCTAssertEqual(Set(bars.bars.keys), Set(rows))
        for id in rows {
            let bar = try XCTUnwrap(bars.bars[id])
            XCTAssertTrue(bar.superview === content.barSlot(forPane: id), "a bar is not over its own pane")
            XCTAssertEqual(bar.model.url, session.tab(id)?.url)
            XCTAssertEqual(bar.model.isFocused, id == rows[1])
        }
    }

    func testABarsPressFocusesItsPaneAndItsButtonsActOnItsSplit() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        let (_, bars) = show(split, in: session)
        let left = try XCTUnwrap(bars.bars[rows[0]])

        left.onFocusRequest?()
        XCTAssertEqual(session.activeTabID, rows[0])

        left.onSwap?()
        XCTAssertEqual(session.split(containing: rows[0])?.tabIDs, [rows[1], rows[0]])

        left.onClose?()
        XCTAssertNil(session.tab(rows[0]), "Close Pane closed another tab than its own")
        XCTAssertNotNil(session.tab(rows[1]))
        XCTAssertTrue(session.splits.isEmpty)
    }

    func testTakingTheSplitAwayTakesItsBars() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        let (_, bars) = show(split, in: session)
        let bar = try XCTUnwrap(bars.bars[rows[0]])

        bars.show(nil, in: nil, focused: rows[0])

        XCTAssertTrue(bars.bars.isEmpty)
        XCTAssertNil(bar.superview)
    }

    // MARK: - Ways in

    func testADropOnAnEdgePutsTheTabOnThatSide() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])

        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0], axis: .vertical, first: true))

        XCTAssertEqual(split.tabIDs, [rows[1], rows[0]])
        XCTAssertEqual(split.axis, .vertical)
        XCTAssertEqual(session.split(containing: rows[0]), split)
        XCTAssertEqual(session.activeTabID, rows[1])
    }

    func testOptionClickingARowSplitsItWithTheTabOnScreen() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])

        session.splitWithCurrent(rows[1], inWindow: session.keyWindowID)

        XCTAssertEqual(session.split(containing: rows[0])?.tabIDs, [rows[0], rows[1]])
        session.splitWithCurrent(rows[1], inWindow: session.keyWindowID)
        XCTAssertEqual(session.splits.count, 1, "the same two tabs were split twice")
    }

    // MARK: - The split row's menu

    func testTheMenuMovesTheSplitToAnotherSpaceAsOneUnit() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        let other = try await session.createSpace(name: "Two").id

        let actions = try XCTUnwrap(session.splitMenuActions(for: split.id))
        XCTAssertEqual(actions.spaces.map(\.space.id), [other])
        actions.spaces.first?.move()

        let moved = try XCTUnwrap(session.split(containing: rows[0]))
        XCTAssertEqual(moved.id, split.id)
        XCTAssertEqual(moved.spaceID, other)
        XCTAssertEqual(moved.tabIDs, split.tabIDs)
        XCTAssertTrue(rows.allSatisfy { session.tab($0)?.spaceID == other })
    }

    func testTheMenuClosesEveryPane() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))

        session.splitMenuActions(for: split.id)?.closeAll()

        XCTAssertNil(session.tab(rows[0]))
        XCTAssertNil(session.tab(rows[1]))
        XCTAssertNotNil(session.tab(rows[2]))
        XCTAssertTrue(session.splits.isEmpty)
    }

    func testTheMenuOffersSeparateSwapMoveAndCloseAll() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        _ = try await session.createSpace(name: "Two")

        let menu = SplitMenu.build(actions: try XCTUnwrap(session.splitMenuActions(for: split.id)))

        // A title carries its glyph ahead of a tab (`SidebarMenu.label`).
        let words = menu.items.filter { !$0.isSeparatorItem }.compactMap { $0.title.components(separatedBy: "\t").last }
        XCTAssertEqual(words, ["Separate", "Swap Panes", "Move to Space", "Close All"])
    }

    // MARK: - Helpers

    private func show(_ split: Split, in session: BrowserSession) -> (SplitContentView, PaneBarsController) {
        let content = SplitContentView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        content.show(split, pages: [:], focused: session.activeTabID ?? split.tabIDs[0])
        let bars = PaneBarsController(session: session, windowID: session.keyWindowID)
        bars.show(split, in: content, focused: session.activeTabID)
        return (content, bars)
    }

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
