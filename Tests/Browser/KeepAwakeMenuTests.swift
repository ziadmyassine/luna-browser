//
//  KeepAwakeMenuTests.swift
//  LunaTests
//
//  The tab menu's Keep Awake submenu: where it stands, what it says about the
//  tab when it opens, and what each choice does. A choice is stored on the
//  tab and never wakes one that is asleep: it applies from the next time the
//  tab is opened. Keep Tab Awake… is the same submenu from the View menu and
//  the Command Bar (§20.2).
//
//  Nothing here is put on screen.
//

import AppKit
import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class KeepAwakeMenuTests: XCTestCase {

    private var directory: URL!
    private var session: BrowserSession!

    override func setUp() async throws {
        directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        session = try await BrowserSession.restored(store: BrowserStore(path: directory.appending(path: "luna.sqlite")))
        TabLifecycle.install(in: session)
    }

    override func tearDown() async throws {
        TabLifecycle.uninstall(from: session)
        session.tearDown()
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - In the tab menu

    func testKeepAwakeFollowsMuteSite() throws {
        let tab = try addTab()
        let menu = TabMenu.build(for: try XCTUnwrap(session.tab(tab)), isMuted: false, actions: session.tabMenuActions(for: tab))
        let titles = menu.items.map(words)
        let mute = try XCTUnwrap(titles.firstIndex(of: "Mute Site"))
        XCTAssertEqual(titles[mute + 1], "Keep Awake")
        XCTAssertNotNil(menu.items[mute + 1].submenu)
    }

    // MARK: - What it says

    /// A cold tab: the header says so, the memory line says what opening it
    /// costs, the three choices are there and there is nothing to stop.
    func testAColdTabsSubmenu() throws {
        let menu = try XCTUnwrap(session.keepAwakeMenu(forTab: try addTab()))
        XCTAssertTrue(menu.items[0].isSectionHeader)
        XCTAssertEqual(menu.items[0].title, "Asleep")
        XCTAssertEqual(menu.items[1].title, "Reloads when you open it")
        XCTAssertFalse(menu.items[1].isEnabled)
        XCTAssertEqual(choices(menu), ["For 1 Hour", "For 4 Hours", "Always"])
        XCTAssertNil(item("Stop Keeping Awake", in: menu))
        XCTAssertTrue(menu.items.allSatisfy { $0.state == .off })
    }

    // MARK: - What each choice does

    /// The owner's rule: keeping an asleep tab awake does not wake it.
    func testForOneHourKeepsAColdTabAwakeWithoutWakingIt() throws {
        let tab = try addTab()
        let before = Date()
        try perform("For 1 Hour", in: XCTUnwrap(session.keepAwakeMenu(forTab: tab)))

        guard case let .until(end) = session.tab(tab)?.keepAwake else { return XCTFail("not kept awake for a time") }
        XCTAssertEqual(end.timeIntervalSince(before), 3600, accuracy: 5)
        XCTAssertNil(session.controller(for: tab), "choosing Keep Awake woke the tab")
    }

    func testForFourHoursAlwaysAndStop() throws {
        let tab = try addTab()
        let before = Date()
        try perform("For 4 Hours", in: XCTUnwrap(session.keepAwakeMenu(forTab: tab)))
        guard case let .until(end) = session.tab(tab)?.keepAwake else { return XCTFail("not kept awake for a time") }
        XCTAssertEqual(end.timeIntervalSince(before), 4 * 3600, accuracy: 5)
        var menu = try XCTUnwrap(session.keepAwakeMenu(forTab: tab))
        XCTAssertEqual(item("For 4 Hours", in: menu)?.state, .on)
        XCTAssertEqual(item("For 1 Hour", in: menu)?.state, .off)

        try perform("Always", in: menu)
        XCTAssertEqual(session.tab(tab)?.keepAwake, .always)
        menu = try XCTUnwrap(session.keepAwakeMenu(forTab: tab))
        XCTAssertEqual(item("Always", in: menu)?.state, .on)

        try perform("Stop Keeping Awake", in: menu)
        XCTAssertNil(session.tab(tab)?.keepAwake)
        XCTAssertNil(item("Stop Keeping Awake", in: try XCTUnwrap(session.keepAwakeMenu(forTab: tab))))
        XCTAssertNil(session.controller(for: tab))
    }

    /// A live tab kept awake: the header is the choice, the memory line is
    /// the process's, and the row's cup set includes it.
    func testALiveKeptTabSaysUntilWhenAndCarriesTheCup() throws {
        let tab = try addTab()
        session.ensureController(for: try XCTUnwrap(session.tab(tab))).activate()
        session.setKeepAwake(.always, tab: tab)

        let menu = try XCTUnwrap(session.keepAwakeMenu(forTab: tab))
        XCTAssertEqual(menu.items[0].title, "Kept awake")
        XCTAssertTrue(session.keptAwakeTabIDs.contains(tab))

        session.setKeepAwake(nil, tab: tab)
        XCTAssertFalse(session.keptAwakeTabIDs.contains(tab))
    }

    /// No cup on a sleeping tab: after a relaunch nearly every tab is asleep.
    func testAColdKeptTabHasNoCup() throws {
        let tab = try addTab()
        session.setKeepAwake(.always, tab: tab)
        XCTAssertFalse(session.keptAwakeTabIDs.contains(tab))
    }

    /// A timed keep-awake that has run out is cleared by the sweep, so the cup
    /// goes without anything in the list ticking.
    func testTheSweepClearsALapsedKeepAwake() throws {
        let tab = try addTab()
        session.setKeepAwake(.until(Date().addingTimeInterval(-1)), tab: tab)
        session.enforceLiveTabBudget()
        XCTAssertNil(session.tab(tab)?.keepAwake)
    }

    // MARK: - From the keyboard (§20.2)

    func testKeepTabAwakeIsACommandInTheViewMenuAndTheCommandBar() throws {
        let command = BrowserCommand.keepTabAwake
        XCTAssertEqual(command.title, "Keep Tab Awake…")
        XCTAssertNotNil(BrowserCommand.command(id: command.id))
        XCTAssertNotNil(command.symbolName, "left out of the Command Bar")
        XCTAssertTrue(command.defaults.isEmpty, "no convention to ship a key for")

        MainMenu.rebuild(in: NSApplication.shared)
        let view = try XCTUnwrap(NSApp.mainMenu?.items.first { $0.title == "View" }?.submenu)
        XCTAssertNotNil(view.items.first { $0.action == command.action }, "View has no Keep Tab Awake…")
    }

    // MARK: - Fixtures

    private func addTab() throws -> UUID {
        let space = try XCTUnwrap(session.spaces.first).id
        let tab = Tab(spaceID: space, kind: .today, url: URL(string: "https://example.com/")!, title: "Example")
        session.persistAll(session.list.insert(tab))
        return tab.id
    }

    /// An item's words without the glyph in front of them (`SidebarMenu.glyphItem`).
    private func words(_ item: NSMenuItem) -> String {
        item.title.components(separatedBy: "\t").last ?? item.title
    }

    private func item(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        menu.items.first { words($0) == title }
    }

    private func choices(_ menu: NSMenu) -> [String] {
        menu.items.filter { $0.isEnabled && !$0.isSeparatorItem && !$0.isSectionHeader }.map(words)
            .filter { $0 != "Stop Keeping Awake" }
    }

    private func perform(_ title: String, in menu: NSMenu) throws {
        let index = try XCTUnwrap(menu.items.firstIndex { words($0) == title }, "no \(title)")
        menu.performActionForItem(at: index)
    }
}
