//
//  SplitDropZoneTests.swift
//  LunaTests
//
//  §10.2's drop zones on the page: the outer third on each side splits toward
//  that side, the middle splits nothing.
//

import AppKit
import XCTest
@testable import Luna

final class SplitDropZoneTests: XCTestCase {

    private let page = CGRect(x: 100, y: 50, width: 900, height: 600)

    private func zone(_ fx: CGFloat, _ fy: CGFloat, flipped: Bool = false) -> SplitDropZone.Edge? {
        let point = CGPoint(x: page.minX + fx * page.width, y: page.minY + fy * page.height)
        return SplitDropZone.zone(for: point, in: page, isFlipped: flipped)
    }

    func testTheMiddleThirdSplitsNothing() {
        XCTAssertNil(zone(0.5, 0.5))
        XCTAssertNil(zone(0.34, 0.66))
        XCTAssertNil(zone(0.66, 0.34))
    }

    func testEachEdgeOwnsItsOuterThird() {
        XCTAssertEqual(zone(0.1, 0.5), .left)
        XCTAssertEqual(zone(0.9, 0.5), .right)
        // Unflipped: y grows upward, so the high third is the top.
        XCTAssertEqual(zone(0.5, 0.9), .top)
        XCTAssertEqual(zone(0.5, 0.1), .bottom)
    }

    func testAFlippedViewReadsTopFromItsOrigin() {
        XCTAssertEqual(zone(0.5, 0.1, flipped: true), .top)
        XCTAssertEqual(zone(0.5, 0.9, flipped: true), .bottom)
        XCTAssertEqual(zone(0.1, 0.5, flipped: true), .left)
    }

    func testTheThirdLineItselfBelongsToTheMiddle() {
        XCTAssertNil(zone(1.0 / 3, 0.5))
        XCTAssertNil(zone(2.0 / 3, 0.5))
        XCTAssertEqual(zone(1.0 / 3 - 0.01, 0.5), .left)
    }

    /// A corner is in two outer thirds at once; the nearer edge, measured as
    /// a fraction of the page, wins, so a wide page does not favour its sides.
    func testACornerGoesToTheNearerEdge() {
        XCTAssertEqual(zone(0.05, 0.2), .left)
        XCTAssertEqual(zone(0.2, 0.05), .bottom)
        XCTAssertEqual(zone(0.95, 0.8), .right)
        XCTAssertEqual(zone(0.8, 0.97), .top)
    }

    /// Side by side is the first release's only layout, so a dead-even
    /// corner goes to the side rather than the top or bottom.
    func testAnExactDiagonalPrefersTheSide() {
        XCTAssertEqual(zone(0.1, 0.1), .left)
        XCTAssertEqual(zone(0.9, 0.9), .right)
    }

    func testOutsideThePageOrOnAnEmptyOneIsNoZone() {
        XCTAssertNil(zone(-0.1, 0.5))
        XCTAssertNil(zone(0.5, 1.2))
        XCTAssertNil(SplitDropZone.zone(for: .zero, in: .zero))
    }

    func testTheEdgesAreTheirOwnAxis() {
        XCTAssertTrue(SplitDropZone.Edge.left.isHorizontal)
        XCTAssertTrue(SplitDropZone.Edge.right.isHorizontal)
        XCTAssertFalse(SplitDropZone.Edge.top.isHorizontal)
        XCTAssertFalse(SplitDropZone.Edge.bottom.isHorizontal)
    }

    /// The placeholder waits for the same intent delay as every other
    /// hover-revealed thing in Luna, and stays inside §6's ceiling.
    func testThePlaceholderWaitsForTheIntentDelay() {
        XCTAssertEqual(SplitDropZone.hoverDelay, Tokens.Motion.hoverPeekDelay)
        XCTAssertLessThanOrEqual(SplitDropZone.hoverDelay, 0.35)
    }

    /// The dropped tab takes the side it was dropped on: first for left and
    /// top, side by side for left and right.
    func testAnEdgeSaysWhereTheDroppedTabsPaneGoes() {
        XCTAssertEqual(SplitDropZone.Edge.left.axis, .horizontal)
        XCTAssertEqual(SplitDropZone.Edge.bottom.axis, .vertical)
        XCTAssertTrue(SplitDropZone.Edge.left.isFirst)
        XCTAssertTrue(SplitDropZone.Edge.top.isFirst)
        XCTAssertFalse(SplitDropZone.Edge.right.isFirst)
        XCTAssertFalse(SplitDropZone.Edge.bottom.isFirst)
    }

    func testThePlaceholderCoversTheHalfThePaneWillTake() {
        XCTAssertEqual(SplitDropZone.paneBox(for: .left, in: page), CGRect(x: 100, y: 50, width: 450, height: 600))
        XCTAssertEqual(SplitDropZone.paneBox(for: .right, in: page), CGRect(x: 550, y: 50, width: 450, height: 600))
        XCTAssertEqual(SplitDropZone.paneBox(for: .top, in: page), CGRect(x: 100, y: 350, width: 900, height: 300))
        XCTAssertEqual(SplitDropZone.paneBox(for: .top, in: page, isFlipped: true), CGRect(x: 100, y: 50, width: 900, height: 300))
        XCTAssertEqual(SplitDropZone.paneBox(for: .bottom, in: page), CGRect(x: 100, y: 50, width: 900, height: 300))
    }
}
