//
//  SidebarSplitListTests.swift
//  LunaTests
//
//  §10.3 in `SidebarList`: a split is one row, keyed on whichever of its tabs
//  the list reaches first, and the panes without a row still count in every
//  index a drop means.
//

import BrowserKit
import XCTest
@testable import Luna

final class SidebarSplitListTests: XCTestCase {

    private let space = UUID()

    private func tab(_ name: String, kind: TabKind = .today) -> Tab {
        Tab(spaceID: space, kind: kind, url: URL(string: "https://\(name).example")!, title: name)
    }

    func testASplitIsOneRowWhereItsFirstListedTabStands() {
        let (a, b, c) = (tab("a"), tab("b"), tab("c"))
        // Pane order is c, a: the row stands where a does, and lists c first.
        let list = SidebarList(today: [.tab(a), .tab(b), .tab(c)], splits: [[c.id, a.id]])

        XCTAssertEqual(list.rows, [.addTab, .tab(a.id), .tab(b.id)])
        XCTAssertEqual(list.panes(at: 1)?.map(\.id), [c.id, a.id])
        XCTAssertNil(list.panes(at: 2))
        XCTAssertEqual(list.listed.map(\.id), [a.id, b.id])
    }

    func testEveryPaneFindsTheSplitsRow() {
        let (a, b) = (tab("a"), tab("b"))
        let list = SidebarList(today: [.tab(a), .tab(b)], splits: [[a.id, b.id]])

        XCTAssertEqual(list.row(of: a.id), 1)
        XCTAssertEqual(list.row(of: b.id), 1)
    }

    /// The hidden pane's slot is still the session's index: below b's row is
    /// index 2, which is before c in the run `reorderTab` counts.
    func testDropsBelowASplitCountTheHiddenPane() {
        let (a, b, c) = (tab("a"), tab("b"), tab("c"))
        let list = SidebarList(today: [.tab(a), .tab(b), .tab(c)], splits: [[a.id, c.id]])

        XCTAssertEqual(list.rows, [.addTab, .tab(a.id), .tab(b.id)])
        XCTAssertEqual(list.destination(forRow: 2, isBelowMidpoint: true).index, 2)
        XCTAssertEqual(list.currentIndex(of: c.id, in: SidebarDestination(kind: .today, groupID: nil, index: 0)), 2)
    }

    func testASplitWithOnlyOnePaneInTheListIsAnOrdinaryRow() {
        let a = tab("a")
        let list = SidebarList(today: [.tab(a)], splits: [[a.id, UUID()]])

        XCTAssertEqual(list.rows, [.addTab, .tab(a.id)])
        XCTAssertNil(list.panes(at: 1))
    }

    /// A pane in a shut folder still draws in the split's row, and its own row
    /// stays out of the folder.
    func testAPaneInsideAFolderJoinsTheRowOutsideIt() {
        let (a, b) = (tab("a"), tab("b"))
        let folder = TabGroup(spaceID: space, name: "f", kind: .today, isCollapsed: false)
        let list = SidebarList(today: [.tab(a), .group(folder, tabs: [b])], splits: [[a.id, b.id]])

        XCTAssertEqual(list.panes(at: 1)?.map(\.id), [a.id, b.id])
        XCTAssertFalse(list.rows.contains(.tab(b.id)))
    }
}
