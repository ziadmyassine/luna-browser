//
//  TabHoverCardTests.swift
//  LunaTests
//
//  The read-only card beside the sidebar after the pointer rests on a row:
//  never for the selected tab, never during a drag, moved rather than re-shown
//  between rows, gone when the pointer leaves the list. The rest timer's body
//  is called directly instead of waiting out the delay. The window is never
//  ordered in, so nothing is put on screen.
//

import AppKit
import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class TabHoverCardTests: XCTestCase {

    private let space = UUID()
    private lazy var tabs = (0 ..< 4).map { index in
        Tab(spaceID: space, kind: .today, url: URL(string: "https://site\(index).example/")!,
            title: "Tab \(index)", order: index)
    }
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.close()
        window = nil
    }

    private func controller(active: Int = 0) -> TabListController {
        let host = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 900, height: 600), styleMask: [.borderless],
            backing: .buffered, defer: true
        )
        host.isReleasedWhenClosed = false
        window = host
        let controller = TabListController()
        controller.scrollView.frame = NSRect(x: 0, y: 0, width: 260, height: 600)
        host.contentView?.addSubview(controller.scrollView)
        controller.show(saved: [], today: tabs.map(SidebarSlot.tab), essentials: [], activeTabID: tabs[active].id)
        controller.table.layoutSubtreeIfNeeded()
        controller.hoverCardSummary = { id in
            TabHoverCard.Summary(host: "site.example", status: "Sleeps in 12 min \(id)", memory: "640 MB", isKeptAwake: false)
        }
        return controller
    }

    private func row(_ index: Int, in list: TabListController) throws -> Int {
        try XCTUnwrap(list.list.row(of: tabs[index].id))
    }

    /// Level with the row's top, a pop-out gap off the list's edge.
    private func assertStandsBeside(_ row: Int, card: TabHoverCard, in list: TabListController) throws {
        card.layoutSubtreeIfNeeded()
        let rowRect = card.convert(list.table.rect(ofRow: row), from: list.table)
        let column = card.convert(list.scrollView.bounds, from: list.scrollView)
        XCTAssertEqual(card.body.frame.maxY, rowRect.maxY, accuracy: 1, "not level with the row")
        XCTAssertEqual(card.body.frame.minX, column.maxX + Tokens.Metric.historyPopoutGap, accuracy: 1)
        XCTAssertEqual(card.body.frame.width, Tokens.Metric.tabCardWidth)
    }

    func testNoCardForTheSelectedTab() throws {
        let list = controller(active: 1)
        XCTAssertNil(list.hoverCardTarget(forRow: try row(1, in: list)))
        list.setHovered(try row(1, in: list))
        list.hoverRestElapsed()
        XCTAssertNil(list.hoverCard, "the selected tab's page is already on screen")
    }

    func testNoCardWhileDragging() throws {
        let list = controller()
        list.isDragging = true
        XCTAssertNil(list.hoverCardTarget(forRow: try row(2, in: list)))
    }

    func testNoCardForANonTabRow() throws {
        let list = controller()
        let addTab = try XCTUnwrap(list.list.rows.firstIndex(of: .addTab))
        XCTAssertNil(list.hoverCardTarget(forRow: addTab))
    }

    /// Up after the rest, then straight to the next row the pointer is on,
    /// the same card rather than a new one, and gone off the list.
    func testTheCardFollowsThePointerAndLeavesWithIt() throws {
        let list = controller()
        list.setHovered(try row(2, in: list))
        XCTAssertNil(list.hoverCard, "not before the rest")
        list.hoverRestElapsed()
        let card = try XCTUnwrap(list.hoverCard)
        XCTAssertEqual(card.shownTabID, tabs[2].id)
        XCTAssertEqual(card.titleText, "Tab 2")
        XCTAssertTrue(card.statusText.hasSuffix(tabs[2].id.uuidString))
        XCTAssertNil(card.hitTest(NSPoint(x: card.body.frame.midX, y: card.body.frame.midY)), "the card took a click")
        try assertStandsBeside(row(2, in: list), card: card, in: list)

        list.setHovered(try row(3, in: list))
        XCTAssertTrue(list.hoverCard === card, "moving rows re-showed the card")
        XCTAssertEqual(card.shownTabID, tabs[3].id)
        try assertStandsBeside(row(3, in: list), card: card, in: list)

        list.setHovered(try row(0, in: list))
        XCTAssertNil(list.hoverCard, "the selected tab's row closes it")

        list.setHovered(try row(2, in: list))
        list.hoverRestElapsed()
        XCTAssertNotNil(list.hoverCard)
        list.setHovered(nil)
        XCTAssertNil(list.hoverCard, "leaving the list closes it")
    }

    /// The longest status takes a second line, not an ellipsis, and the card
    /// grows by that line; the next row's short status gives it back.
    func testALongStatusWrapsAndTheCardGrows() throws {
        let list = controller()
        list.hoverCardSummary = { id in
            let long = id == self.tabs[2].id
            return TabHoverCard.Summary(
                host: "site.example",
                status: long ? "Asleep because your Mac ran out of memory" : "Sleeps in 12 min",
                memory: long ? nil : "640 MB",
                isKeptAwake: long
            )
        }
        list.setHovered(try row(3, in: list))
        list.hoverRestElapsed()
        let card = try XCTUnwrap(list.hoverCard)
        card.layoutSubtreeIfNeeded()
        let short = card.body.frame.height

        list.setHovered(try row(2, in: list))
        card.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(card.body.frame.height, short)
        try assertStandsBeside(row(2, in: list), card: card, in: list)

        list.setHovered(try row(3, in: list))
        card.layoutSubtreeIfNeeded()
        XCTAssertEqual(card.body.frame.height, short)
    }
}
