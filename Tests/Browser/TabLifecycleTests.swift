//
//  TabLifecycleTests.swift
//  LunaTests
//
//  §19.2 as the session runs it: the profile memory pressure picks, Luna
//  Control's wakes counted against the same budget as the user's tabs, a
//  hibernated tab giving its controller back, and the keep-awake exemption.
//
//  Tabs are woken without selecting them and with `lastActiveAt` set in the
//  past, so the sweep sees them as idle without the test waiting minutes.
//  Their web views have no size, so the sweep skips the snapshot and
//  hibernates in the same turn.
//

import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class TabLifecycleTests: XCTestCase {

    private var directory: URL!
    private var sessions: [BrowserSession] = []

    override func setUpWithError() throws {
        directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        for session in sessions {
            TabLifecycle.uninstall(from: session)
            session.tearDown()
        }
        sessions = []
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Adaptive profile

    /// Fourth most recent and idle six minutes: kept while memory is free,
    /// put to sleep by the first ordinary sweep after a warning, kept again
    /// once macOS says memory is back to normal.
    func testAWarningTightensTheSweepAndNormalRelaxesIt() async throws {
        let session = try await makeSession()
        let tabs = try addTabs(4, to: session, idle: 6 * 60)
        for tab in tabs { wake(tab, in: session) }
        let fourth = tabs[0].id

        session.enforceLiveTabBudget()
        XCTAssertNotNil(session.controller(for: fourth)?.webView, "relaxed: inside the budget of 8")

        TabLifecycle.memoryPressureChanged(.warning, in: session)
        // The warning's own sweep keeps MRU-3, so the fourth goes at once;
        // wake it again, unpromoted, to see what the ordinary sweep does now.
        session.ensureController(for: try XCTUnwrap(session.tab(fourth))).activate()
        session.enforceLiveTabBudget()
        XCTAssertNil(session.controller(for: fourth)?.webView, "tight: outside MRU-3 and idle past 5 min")

        TabLifecycle.memoryPressureChanged(.normal, in: session)
        session.ensureController(for: try XCTUnwrap(session.tab(fourth))).activate()
        session.enforceLiveTabBudget()
        XCTAssertNotNil(session.controller(for: fourth)?.webView, "relaxed again after .normal")
    }

    // MARK: - Luna Control

    /// The budget is full and every tab is idle past the threshold: an agent
    /// waking a cold tab costs the oldest one its web view, exactly as the
    /// user choosing that tab would, and the selection does not move.
    func testAControlWakeGoesThroughTheBudget() async throws {
        let session = try await makeSession()
        let tabs = try addTabs(HibernationPolicy.relaxed.liveBudget + 1, to: session, idle: 2 * 60 * 60)
        for tab in tabs.dropLast() { wake(tab, in: session) }
        let selected = session.activeTabID

        XCTAssertNotNil(session.wakeForControl(try XCTUnwrap(tabs.last).id)?.webView)

        XCTAssertNil(session.controller(for: tabs[0].id)?.webView, "the oldest live tab should have gone to sleep")
        XCTAssertNotNil(session.controller(for: tabs[1].id)?.webView, "only the one past the budget")
        XCTAssertEqual(session.recentTabs.first, tabs.last?.id, "a woken tab is used now, like any other")
        XCTAssertEqual(session.activeTabID, selected, "a control wake never selects")
    }

    func testAControlOpenedTabGoesThroughTheBudget() async throws {
        let session = try await makeSession()
        let tabs = try addTabs(HibernationPolicy.relaxed.liveBudget, to: session, idle: 2 * 60 * 60)
        for tab in tabs { wake(tab, in: session) }
        let folder = session.controlFolder(named: "Agent", previously: nil)

        let opened = session.openControlledTab(url: URL(string: "about:blank"), in: folder)

        XCTAssertNotNil(session.controller(for: opened)?.webView)
        XCTAssertNil(session.controller(for: tabs[0].id)?.webView, "the oldest live tab should have gone to sleep")
        XCTAssertNotEqual(session.activeTabID, opened)
    }

    // MARK: - Freed controllers

    /// Hibernating hands the controller back; what the tab was showing, where
    /// it could go back to and its mute live on without it.
    ///
    /// The pages are simulated responses: file loads were refused on the CI
    /// runner, and the history is what is restored, not the page's bytes.
    func testTheSweepDropsTheControllerAndAWakeRestoresTheTab() async throws {
        let session = try await makeSession()
        let first = try XCTUnwrap(URL(string: "https://example.invalid/first"))
        let second = try XCTUnwrap(URL(string: "https://example.invalid/second"))
        let tab = try XCTUnwrap(addTabs(1, to: session, idle: 2 * 60 * 60).first)
        let controller = session.ensureController(for: tab)
        controller.activate()
        try await settle(controller)
        for url in [first, second] {
            controller.webView?.loadSimulatedRequest(URLRequest(url: url), responseHTML: "<p>\(url.lastPathComponent)</p>")
            try await settle(controller)
        }
        XCTAssertEqual(controller.webView?.backForwardList.currentItem?.url, second, "the fixture did not navigate")
        session.setMuted(true, tab: tab.id)

        // Not in `recentTabs`: outside any budget, idle for two hours.
        session.enforceLiveTabBudget()
        XCTAssertNil(session.controllers[tab.id], "a hibernated tab should not keep its controller")

        let woken = try XCTUnwrap(session.wakeForControl(tab.id))
        let list = try XCTUnwrap(woken.webView?.backForwardList)
        XCTAssertEqual(list.currentItem?.url, second)
        XCTAssertEqual(list.backItem?.url, first)
        XCTAssertTrue(woken.isMuted)
    }

    // MARK: - Keep awake

    /// The API the sleep-time UI reads: nil for a tab kept awake, a date for
    /// one that will go, and the choice written through to the row.
    func testKeepAwakeIsStoredAndHonoured() async throws {
        let session = try await makeSession()
        let tabs = try addTabs(HibernationPolicy.relaxed.liveBudget + 1, to: session, idle: 2 * 60 * 60)
        for tab in tabs { wake(tab, in: session) }
        let oldest = tabs[0].id

        session.setKeepAwake(.always, tab: oldest)
        XCTAssertEqual(session.tab(oldest)?.keepAwake, .always)
        XCTAssertNil(TabLifecycle.expectedSleep(of: oldest, in: session))
        session.enforceLiveTabBudget()
        XCTAssertNotNil(session.controller(for: oldest)?.webView, "kept awake")

        session.setKeepAwake(nil, tab: oldest)
        XCTAssertNotNil(TabLifecycle.expectedSleep(of: oldest, in: session))
        session.enforceLiveTabBudget()
        XCTAssertNil(session.controller(for: oldest)?.webView)
    }

    // MARK: - Hooks for the other halves of memory pressure

    /// A warning or a critical event reaches the memory log and the
    /// extensions; the return to normal reaches neither.
    func testPressureIsHandedOnButNormalIsNot() async throws {
        let session = try await makeSession()
        var heard: [MemoryPressure] = []
        let original = TabLifecycle.relievePressure
        TabLifecycle.relievePressure = { level, _ in heard.append(level) }
        defer { TabLifecycle.relievePressure = original }

        TabLifecycle.memoryPressureChanged(.warning, in: session)
        TabLifecycle.memoryPressureChanged(.critical, in: session)
        TabLifecycle.memoryPressureChanged(.normal, in: session)

        XCTAssertEqual(heard, [.warning, .critical])
    }

    /// `chrome.tabs.discard` puts a tab to sleep as the sweep does, controller
    /// and all.
    func testAnExtensionDiscardFreesTheController() async throws {
        let session = try await makeSession()
        let tab = try XCTUnwrap(addTabs(1, to: session, idle: 0).first)
        wake(tab, in: session)

        session.discardForExtension(tab.id)

        XCTAssertNil(session.controllers[tab.id])
        XCTAssertNotNil(session.tab(tab.id), "the tab itself stays")
    }

    // MARK: - Fixtures

    private func makeSession() async throws -> BrowserSession {
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        let session = try await BrowserSession.restored(store: store)
        TabLifecycle.install(in: session)
        sessions.append(session)
        return session
    }

    /// Loose tabs in the seeded Space, last used `idle` seconds ago, none awake.
    private func addTabs(
        _ count: Int, to session: BrowserSession, idle: TimeInterval, url: URL = URL(string: "about:blank")!
    ) throws -> [Tab] {
        let space = try XCTUnwrap(session.spaces.first).id
        let tabs = (0 ..< count).map { index in
            Tab(spaceID: space, kind: .today, url: url, title: "Tab \(index)",
                lastActiveAt: Date().addingTimeInterval(-idle), order: index)
        }
        for tab in tabs { session.persistAll(session.list.insert(tab)) }
        return tabs
    }

    /// Live and most recent, without being selected or touching `lastActiveAt`.
    private func wake(_ tab: Tab, in session: BrowserSession) {
        session.ensureController(for: tab).activate()
        session.promote(tab.id)
    }

    private func settle(_ controller: TabController) async throws {
        let view = try XCTUnwrap(controller.webView)
        try await Task.sleep(for: .milliseconds(100))
        for _ in 0 ..< 100 where view.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(100))
    }
}
