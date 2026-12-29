//
//  SidebarSplitRowWiringTests.swift
//  LunaTests
//
//  §10.3 in the list: a split's row is a `SidebarSplitRow`, a press on half of
//  it reports that half's tab, the selected row marks the focused pane, the
//  hover pill stands on one pane, and the menu is the split's. Measured off the
//  controller's own views; nothing is put on screen.
//

import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class SidebarSplitRowWiringTests: XCTestCase {

    private let space = UUID()
    private lazy var tabs = (0 ..< 3).map { index in
        Tab(spaceID: space, kind: .today, url: URL(string: "https://example.com/\(index)")!,
            title: "Tab \(index)", order: index)
    }

    private func makeList(active: UUID, splits: [[UUID]]) -> TabListController {
        let controller = TabListController()
        controller.scrollView.frame = NSRect(x: 0, y: 0, width: 260, height: 500)
        controller.splitPanes = splits
        controller.show(saved: [], today: tabs.map { .tab($0) }, essentials: [], activeTabID: active)
        controller.table.layoutSubtreeIfNeeded()
        return controller
    }

    private func splitRow(in controller: TabListController, at row: Int) throws -> SidebarSplitRow {
        try XCTUnwrap(controller.table.view(atColumn: 0, row: row, makeIfNecessary: true) as? SidebarSplitRow)
    }

    func testASplitsRowIsOneSplitRowMarkingTheFocusedPane() throws {
        let controller = makeList(active: tabs[2].id, splits: [[tabs[0].id, tabs[2].id]])
        let row = try XCTUnwrap(controller.list.row(of: tabs[2].id))
        let view = try splitRow(in: controller, at: row)

        XCTAssertEqual(controller.list.rows, [.addTab, .tab(tabs[0].id), .tab(tabs[1].id)])
        XCTAssertEqual(controller.table.selectedRow, row, "the focused pane's tab did not select the split's row")
        XCTAssertTrue(view.isSelected)
        XCTAssertEqual(view.model.panes.map(\.title), ["Tab 0", "Tab 2"])
        XCTAssertEqual(view.model.focusedIndex, 1)
    }

    func testAPressOnAPaneReportsThatPanesTab() throws {
        let controller = makeList(active: tabs[1].id, splits: [[tabs[0].id, tabs[2].id]])
        var selected: UUID?
        controller.onSelectPane = { selected = $0 }
        let view = try splitRow(in: controller, at: 1)

        view.onSelectPane?(1)

        XCTAssertEqual(selected, tabs[2].id)
    }

    func testARowThatJoinsASplitBecomesASplitRow() throws {
        let controller = makeList(active: tabs[0].id, splits: [])
        XCTAssertTrue(controller.table.view(atColumn: 0, row: 1, makeIfNecessary: true) is SidebarRowView)

        controller.splitPanes = [[tabs[0].id, tabs[1].id]]
        controller.show(saved: [], today: tabs.map { .tab($0) }, essentials: [], activeTabID: tabs[0].id)

        XCTAssertNotNil(try? splitRow(in: controller, at: 1), "the row kept its plain view")
    }

    /// The selected row's other pane takes the hover pill; its focused pane does not.
    func testTheHoverPillStandsOnOnePane() throws {
        let controller = makeList(active: tabs[0].id, splits: [[tabs[0].id, tabs[1].id]])
        let view = try splitRow(in: controller, at: 1)
        view.layoutSubtreeIfNeeded()
        controller.setHovered(1)

        view.mouseMoved(with: try mouse(at: NSPoint(x: view.segmentPillBoxes[1].midX, y: view.bounds.midY), in: view))
        let box = try XCTUnwrap(controller.splitHoverBox() ?? nil, "the other pane took no hover")
        XCTAssertEqual(box, controller.table.convert(view.hoverPillBox(forPane: 1), from: view))

        view.mouseMoved(with: try mouse(at: NSPoint(x: view.segmentPillBoxes[0].midX, y: view.bounds.midY), in: view))
        XCTAssertEqual(controller.splitHoverBox(), .some(nil), "the focused pane took a hover pill over the selection")
    }

    func testASplitRowsMenuIsTheSplitsMenu() throws {
        let controller = makeList(active: tabs[0].id, splits: [[tabs[0].id, tabs[1].id]])
        var asked: UUID?
        controller.splitMenuActions = { id in
            asked = id
            return SplitMenu.Actions(separate: {}, swap: {}, closeAll: {}, spaces: [])
        }

        let menu = try XCTUnwrap(controller.contextMenu(forRow: 1))

        XCTAssertEqual(asked, tabs[0].id)
        // A title carries its glyph ahead of a tab (`SidebarMenu.label`).
        let words = menu.items.filter { !$0.isSeparatorItem }.compactMap { $0.title.components(separatedBy: "\t").last }
        XCTAssertEqual(words, ["Separate", "Swap Panes", "Close All"])
    }

    /// `view` has no window, so the event is placed in the view's own space,
    /// which is what `convert(_:from: nil)` reads it back as.
    private func mouse(at point: NSPoint, in view: NSView) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ))
    }
}
