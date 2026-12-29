//
//  SidebarSplitRowTests.swift
//  LunaTests
//
//  §10.3's split row: one sidebar row cut into a segment per pane. The model
//  answers what each segment draws and where it stands; the view is checked
//  for the three things the list will rely on — which pane a press means,
//  which title is bright, and where the hover pill stands.
//

import AppKit
import XCTest
@testable import Luna

@MainActor
final class SidebarSplitRowTests: XCTestCase {

    private func pane(_ title: String) -> SidebarRowContent {
        var content = SidebarRowContent()
        content.title = title
        return content
    }

    // MARK: - Model

    func testPanesAreCappedAtFourAndFocusIsClamped() {
        let six = (0..<6).map { pane("P\($0)") }
        let model = SidebarSplitRowModel(panes: six, focusedIndex: 9)
        XCTAssertEqual(model.panes.count, SidebarSplitRowModel.maxPanes)
        XCTAssertEqual(model.focusedIndex, 3)
        XCTAssertEqual(SidebarSplitRowModel(panes: [pane("A"), pane("B")], focusedIndex: -2).focusedIndex, 0)
    }

    /// A segment is a favicon and a title. The chips, the folder chevron and
    /// the group indent belong to the row, not to half of it.
    func testASegmentDropsTheRowsFurniture() {
        var full = pane("Docs")
        full.trailing = .close
        full.siteSettings = true
        full.indent = Tokens.Metric.groupIndent
        full.trailingInset = Tokens.Metric.groupMemberTrailingInset
        full.disclosure = .expanded
        full.isLoading = true
        full.hasUnread = true
        let model = SidebarSplitRowModel(panes: [full, pane("Mail")], focusedIndex: 0)
        let segment = model.segments[0]
        XCTAssertEqual(segment.title, "Docs")
        XCTAssertEqual(segment.trailing, .none)
        XCTAssertFalse(segment.siteSettings)
        XCTAssertEqual(segment.indent, 0)
        XCTAssertEqual(segment.trailingInset, 0)
        XCTAssertNil(segment.disclosure)
        XCTAssertTrue(segment.isLoading, "loading is the page's, and each pane has its own")
        XCTAssertTrue(segment.hasUnread)
        XCTAssertEqual(model.indent, Tokens.Metric.groupIndent, "the row keeps the indent")
        XCTAssertEqual(model.trailingInset, Tokens.Metric.groupMemberTrailingInset)
    }

    func testOnlyTheFocusedSegmentOfTheSelectedRowIsLit() {
        let model = SidebarSplitRowModel(panes: [pane("A"), pane("B")], focusedIndex: 1)
        XCTAssertEqual([0, 1].map { model.isLit($0, rowSelected: true) }, [false, true])
        XCTAssertEqual([0, 1].map { model.isLit($0, rowSelected: false) }, [false, false])
    }

    func testThePillIsCutIntoEqualTouchingSegments() {
        let pill = CGRect(x: 8, y: 2, width: 244, height: Tokens.Metric.rowPillHeight)
        for count in 1...4 {
            let boxes = SidebarSplitRowModel.segmentBoxes(inPill: pill, count: count)
            XCTAssertEqual(boxes.count, count)
            XCTAssertEqual(boxes.first?.minX, pill.minX)
            XCTAssertEqual(boxes.last?.maxX ?? 0, pill.maxX, accuracy: 0.001)
            for (left, right) in zip(boxes, boxes.dropFirst()) {
                XCTAssertEqual(left.maxX, right.minX, accuracy: 0.001)
                XCTAssertEqual(left.width, right.width, accuracy: 0.001)
            }
        }
    }

    func testThePillFollowsTheRowsIndent() {
        let row = CGRect(x: 0, y: 0, width: 260, height: Tokens.Metric.tabRowHeight)
        let pill = SidebarSplitRowModel.pillBox(inRow: row, indent: 20, trailingInset: 6)
        XCTAssertEqual(pill.minX, Tokens.Metric.rowInset + 20)
        XCTAssertEqual(pill.maxX, 260 - Tokens.Metric.rowInset - 6)
        XCTAssertEqual(pill.height, Tokens.Metric.rowPillHeight)
        XCTAssertEqual(pill.midY, row.midY)
    }

    /// A press in the row's inset, outside the pill, still means the nearer pane.
    func testAPressMeansTheSegmentUnderIt() {
        let pill = CGRect(x: 8, y: 0, width: 200, height: Tokens.Metric.rowPillHeight)
        XCTAssertEqual(SidebarSplitRowModel.paneIndex(atX: 50, inPill: pill, count: 2), 0)
        XCTAssertEqual(SidebarSplitRowModel.paneIndex(atX: 150, inPill: pill, count: 2), 1)
        XCTAssertEqual(SidebarSplitRowModel.paneIndex(atX: 2, inPill: pill, count: 2), 0)
        XCTAssertEqual(SidebarSplitRowModel.paneIndex(atX: 215, inPill: pill, count: 2), 1)
        XCTAssertEqual(SidebarSplitRowModel.paneIndex(atX: 160, inPill: pill, count: 4), 3)
        XCTAssertNil(SidebarSplitRowModel.paneIndex(atX: 50, inPill: pill, count: 0))
    }

    // MARK: - View

    private func row(_ titles: [String], focused: Int = 0, width: CGFloat = 260) -> SidebarSplitRow {
        let row = SidebarSplitRow(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.tabRowHeight))
        row.configure(SidebarSplitRowModel(panes: titles.map(pane), focusedIndex: focused))
        row.layoutSubtreeIfNeeded()
        return row
    }

    func testEachPaneGetsASegmentAndEachCutAHairline() {
        let two = row(["A", "B"])
        XCTAssertEqual(two.segmentViews.count, 2)
        XCTAssertEqual(two.separators.count, 1)
        let four = row(["A", "B", "C", "D"])
        XCTAssertEqual(four.segmentViews.count, 4)
        XCTAssertEqual(four.separators.count, 3)
        four.configure(SidebarSplitRowModel(panes: [pane("A"), pane("B")], focusedIndex: 0))
        XCTAssertEqual(four.segmentViews.count, 2, "a reused row drops the segments it no longer needs")
        XCTAssertEqual(four.separators.count, 1)
    }

    /// Each segment is a §3.4 row standing on its own part of the pill, so its
    /// favicon is as far inside that part as a tab's favicon is inside its pill.
    func testASegmentIsARowOnItsPartOfThePill() {
        let split = row(["A", "B"])
        let boxes = split.segmentPillBoxes
        for (view, box) in zip(split.segmentViews, boxes) {
            XCTAssertEqual(view.frame.minX, box.minX - Tokens.Metric.rowInset, accuracy: 0.5)
            XCTAssertEqual(view.frame.width, box.width + 2 * Tokens.Metric.rowInset, accuracy: 0.5)
            XCTAssertEqual(view.frame.height, split.bounds.height)
        }
    }

    func testTheHairlineStandsOnTheCut() {
        let split = row(["A", "B"])
        let cut = split.segmentPillBoxes[0].maxX
        let line = split.separators[0]
        XCTAssertEqual(line.frame.midX, cut, accuracy: 0.5)
        XCTAssertEqual(line.frame.width, Tokens.Metric.hairline)
        XCTAssertEqual(line.frame.height, Tokens.Metric.faviconSize)
        XCTAssertEqual(line.frame.midY, split.bounds.midY, accuracy: 0.5)
    }

    func testTheFocusedSegmentIsTheBrightOneOnlyWhenSelected() {
        let split = row(["A", "B"], focused: 1)
        XCTAssertEqual(split.segmentViews.map(\.isSelected), [false, false])
        split.isSelected = true
        XCTAssertEqual(split.segmentViews.map(\.isSelected), [false, true])
        split.configure(SidebarSplitRowModel(panes: [pane("A"), pane("B")], focusedIndex: 0))
        XCTAssertEqual(split.segmentViews.map(\.isSelected), [true, false])
    }

    /// The whole row is one hit target: a label under the pointer must not
    /// swallow the press the table selects with.
    func testTheRowTakesItsOwnPresses() {
        let split = row(["A", "B"])
        let host = NSView(frame: split.frame)
        host.addSubview(split)
        XCTAssertTrue(split.hitTest(NSPoint(x: 40, y: 20)) === split)
        XCTAssertTrue(split.hitTest(NSPoint(x: 220, y: 20)) === split)
        XCTAssertNil(split.hitTest(NSPoint(x: 400, y: 20)))
    }

    func testAPressReportsItsPane() throws {
        let split = row(["A", "B"])
        let window = NSWindow(
            contentRect: split.frame, styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView?.addSubview(split)
        var picked: [Int] = []
        split.onSelectPane = { picked.append($0) }
        for x: CGFloat in [40, 220] {
            let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: split.convert(NSPoint(x: x, y: 20), to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
            split.mouseDown(with: try XCTUnwrap(event))
        }
        XCTAssertEqual(picked, [0, 1])
    }

    /// Hover is the list's own hover pill standing on one segment, at a
    /// tab pill's height — not a wash of the row's own.
    func testTheHoverPillStandsOnOneSegment() {
        let split = row(["A", "B"])
        let box = split.hoverPillBox(forPane: 1)
        XCTAssertEqual(box, split.segmentPillBoxes[1])
        XCTAssertEqual(box.height, Tokens.Metric.rowPillHeight)
        XCTAssertEqual(split.paneIndex(at: NSPoint(x: box.midX, y: box.midY)), 1)
    }

    func testTheRowDoesNotSwell() {
        let split = row(["A", "B"])
        XCTAssertTrue(split.layer.map { CATransform3DIsIdentity($0.transform) } ?? true)
    }
}
