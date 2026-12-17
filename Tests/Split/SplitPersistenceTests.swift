//
//  SplitPersistenceTests.swift
//  LunaTests
//
//  §10's split outliving the gestures around it: a relaunch, a walk to another Space
//  and back, a second window, the auto-archive sweep, and ⌘Z after Close All or a move.
//

import AppKit
import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class SplitPersistenceTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-split-persistence-\(UUID().uuidString)")
    private var windows: [(BrowserWindow, BrowserWindowController)] = []

    override func tearDown() async throws {
        for (window, controller) in windows {
            window.close()
            controller.close()
        }
        windows = []
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Restore

    /// The whole round trip: a split made, resized and stacked in one session comes back
    /// in a new session over the same store, and a window selecting either pane shows both.
    func testARelaunchBringsTheSplitBackWithItsSharesAndAxisOnScreen() async throws {
        let first = try await makeSession()
        let rows = try seed(first, count: 3)
        first.activateTab(rows[0])
        let made = try XCTUnwrap(first.makeSplit(with: rows[2], beside: rows[0], axis: .vertical, first: false))
        first.setFractions([0.3, 0.7], of: made.id)
        await first.persist()
        first.tearDown()

        let again = try await makeSession()
        let restored = try XCTUnwrap(again.split(containing: rows[2]))
        XCTAssertEqual(restored.id, made.id)
        XCTAssertEqual(restored.tabIDs, [rows[0], rows[2]])
        XCTAssertEqual(restored.axis, .vertical)
        XCTAssertEqual(restored.fractions[0], 0.3, accuracy: 1e-9)

        let window = openWindow(on: again)
        again.activateTab(rows[0], inWindow: window.id)
        window.render()

        let view = try XCTUnwrap(splitView(in: window))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.panes.map(\.tabID), [rows[0], rows[2]])
        XCTAssertEqual(view.panes[0].frame.width, view.panes[1].frame.width, accuracy: 1, "not stacked")
        XCTAssertLessThan(view.panes[0].frame.height, view.panes[1].frame.height, "the shares were not restored")
        XCTAssertEqual(again.visibleTabIDs(inWindow: window.id), [rows[0], rows[2]])
    }

    // MARK: - Spaces

    /// Zen loses the split here: away to another Space and back, it must be the same split,
    /// still on screen, with the same pane focused.
    func testSwitchingAwayAndBackKeepsTheSplit() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        let home = session.activeSpaceID
        let other = try await session.createSpace(name: "Other")
        let window = openWindow(on: session)
        session.setKeyWindow(window.id)
        session.activateTab(rows[0], inWindow: window.id)
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        session.setFractions([0.4, 0.6], of: split.id)
        window.render()

        session.switchSpace(other.id, inWindow: window.id)
        window.render()
        XCTAssertNil(splitView(in: window), "the split stayed on screen in another Space")
        session.switchSpace(home, inWindow: window.id)
        window.render()

        XCTAssertEqual(session.split(containing: rows[0]), session.splits.first { $0.id == split.id })
        XCTAssertEqual(session.split(containing: rows[0])?.fractions.first ?? 0, 0.4, accuracy: 1e-9)
        XCTAssertEqual(session.activeTabID(inWindow: window.id), rows[1])
        XCTAssertEqual(splitView(in: window)?.panes.map(\.tabID), [rows[0], rows[1]])
        await session.persist()
        let stored = try await session.store.splits(inSpace: home)
        XCTAssertEqual(stored.map(\.id), [split.id])
    }

    /// Moving goes as one unit, on disk too, so the moved split is the one a relaunch finds.
    func testAMovedSplitIsStoredInItsNewSpace() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        let home = session.activeSpaceID
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        let other = try await session.createSpace(name: "Other")

        session.moveSplit(split.id, toSpace: other.id)
        await session.persist()

        let onDisk = try await session.store.splits(inSpace: other.id)
        XCTAssertEqual(onDisk.map(\.id), [split.id])
        XCTAssertEqual(onDisk.first?.tabIDs, split.tabIDs)
        let left = try await session.store.splits(inSpace: home)
        XCTAssertTrue(left.isEmpty)
    }

    /// §6.6's tear-off on a pane: the split is separated first, the window it left shows the
    /// other pane alone, and the torn tab is a lone page in its new window.
    func testTearingAPaneOffSeparatesTheSplitFirst() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        let source = UUID()
        let target = UUID()
        session.openWindow(source)
        session.openWindow(target)
        session.activateTab(rows[0], inWindow: source)
        session.setKeyWindow(source)
        session.makeSplit(with: rows[1], beside: rows[0])

        session.showTab(rows[1], onlyInWindow: target)

        XCTAssertTrue(session.splits.isEmpty, "the torn tab is still a pane")
        XCTAssertEqual(session.activeTabID(inWindow: target), rows[1])
        XCTAssertEqual(session.activeTabID(inWindow: source), rows[0], "the window left behind did not go to the other pane")
        XCTAssertEqual(session.visibleTabIDs(inWindow: source), [rows[0]])
        XCTAssertEqual(session.visibleTabIDs(inWindow: target), [rows[1]])
        await session.persist()
        let stored = try await session.store.splits(inSpace: session.activeSpaceID)
        XCTAssertTrue(stored.isEmpty)
    }

    // MARK: - Several windows

    /// A tab's page goes to the window that asked for it last (`BrowserWindow.render`), and a
    /// split follows the same rule as one unit: never one pane here and the other there.
    func testASplitShowsInOneWindowAtATime() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        let first = openWindow(on: session)
        let second = openWindow(on: session)
        session.activateTab(rows[0], inWindow: first.id)
        session.setKeyWindow(first.id)
        session.makeSplit(with: rows[1], beside: rows[0])
        session.activateTab(rows[0], inWindow: second.id)

        for (shown, other) in [(first, second), (second, first), (first, second)] {
            other.render()
            shown.render()
            for id in rows {
                let page = try XCTUnwrap(session.controller(for: id)?.webView)
                XCTAssertTrue(page.window === shown.controller.window, "a pane was left in the other window")
            }
        }
    }

    // MARK: - Auto-archive

    /// §6.3's sweep exempts what is on screen, and every pane of a split is on screen,
    /// not only the focused one.
    func testTheArchiveSweepNeverTakesAVisiblePane() async throws {
        let session = try await makeSession()
        let space = session.activeSpaceID
        let old = Date().addingTimeInterval(-48 * 60 * 60)
        let tabs = (0 ..< 3).map {
            Tab(spaceID: space, kind: .today, url: URL(string: "https://example.com/idle-\($0)")!, lastActiveAt: old, order: $0)
        }
        for tab in tabs { session.persistAll(session.list.insert(tab)) }
        let ids = tabs.map(\.id)
        session.splits = [try XCTUnwrap(Split(spaceID: space, tabIDs: [ids[0], ids[1]]))]
        session.activeTabBySpace[space] = ids[1]

        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabLifecycle.autoArchiveHoursKey)
        defaults.set(6.0, forKey: TabLifecycle.autoArchiveHoursKey)
        TabLifecycle.install(in: session)
        defer {
            TabLifecycle.uninstall(from: session)
            defaults.set(saved, forKey: TabLifecycle.autoArchiveHoursKey)
        }

        TabLifecycle.enforceBudget(in: session)

        XCTAssertNotNil(session.tab(ids[0]), "the pane beside the focused one was archived")
        XCTAssertNotNil(session.tab(ids[1]))
        XCTAssertNil(session.tab(ids[2]), "an idle tab off screen was kept")
    }

    // MARK: - Undo

    func testUndoingCloseAllBringsTheSplitBack() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 3)
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0], axis: .vertical, first: false))
        session.setFractions([0.25, 0.75], of: split.id)
        let kept = try XCTUnwrap(session.split(containing: rows[0]))
        session.undoManager.removeAllActions()

        session.splitMenuActions(for: split.id)?.closeAll()
        XCTAssertTrue(session.splits.isEmpty)

        session.undoManager.undo()
        XCTAssertEqual(session.split(containing: rows[0]), kept)
        await session.persist()
        let stored = try await session.store.splits(inSpace: session.activeSpaceID)
        XCTAssertEqual(stored, [kept])

        session.undoManager.redo()
        XCTAssertTrue(session.splits.isEmpty)
        XCTAssertNil(session.tab(rows[0]))

        session.undoManager.undo()
        XCTAssertEqual(session.split(containing: rows[0]), kept, "a second undo did not bring it back")
    }

    func testUndoingAMoveToAnotherSpaceBringsTheSplitBackWhereItWas() async throws {
        let session = try await makeSession()
        let rows = try seed(session, count: 2)
        let home = session.activeSpaceID
        session.activateTab(rows[0])
        let split = try XCTUnwrap(session.makeSplit(with: rows[1], beside: rows[0]))
        let other = try await session.createSpace(name: "Other")
        session.undoManager.removeAllActions()

        session.moveSplit(split.id, toSpace: other.id)
        XCTAssertEqual(session.split(containing: rows[0])?.spaceID, other.id)

        session.undoManager.undo()
        XCTAssertEqual(session.split(containing: rows[0]), split)
        XCTAssertEqual(session.tab(rows[1])?.spaceID, home)

        session.undoManager.redo()
        let moved = try XCTUnwrap(session.split(containing: rows[0]), "redo did not move the split as one unit")
        XCTAssertEqual(moved.spaceID, other.id)
        XCTAssertEqual(moved.tabIDs, split.tabIDs)

        session.undoManager.undo()
        XCTAssertEqual(session.split(containing: rows[0]), split, "a second undo did not bring it back")
    }

    // MARK: - Helpers

    private func seed(_ session: BrowserSession, count: Int) throws -> [UUID] {
        let space = session.activeSpaceID
        let tabs = (0 ..< count).map {
            Tab(spaceID: space, kind: .today, url: URL(string: "https://example.com/page-\($0)")!, order: $0)
        }
        for tab in tabs { session.persistAll(session.list.insert(tab)) }
        return tabs.map(\.id)
    }

    private func makeSession() async throws -> BrowserSession {
        try await BrowserSession.restored(store: BrowserStore(path: directory.appending(path: "luna.sqlite")))
    }

    /// A browser window that is never ordered front, so the test takes no focus.
    private func openWindow(on session: BrowserSession) -> BrowserWindow {
        let controller = BrowserWindowController(remembersFrame: false)
        let window = BrowserWindow(session: session, controller: controller)
        windows.append((window, controller))
        return window
    }

    private func splitView(in window: BrowserWindow) -> SplitContentView? {
        func find(_ view: NSView) -> SplitContentView? {
            (view as? SplitContentView) ?? view.subviews.lazy.compactMap(find).first
        }
        return window.controller.window?.contentView.flatMap(find)
    }
}
