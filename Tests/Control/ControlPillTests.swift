//
//  ControlPillTests.swift
//  LunaTests
//
//  The one Luna Control marker over the page: the session's activity pill
//  carries Take Over while that session acts on the page in front, takes
//  clicks only on its own shape, and is dragged to a corner that is kept.
//

import AppKit
import LunaControl
import XCTest
@testable import Luna

@MainActor
final class ControlPillTests: XCTestCase {

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: ControlPillCorner.defaultsKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: ControlPillCorner.defaultsKey)
        super.tearDown()
    }

    private func shown(_ agent: String, front: ControlActivity.Front? = nil) -> ControlActivity.Shown {
        ControlActivity.Shown(
            entry: ControlActivity.entry(for: .listTabs, agent: agent, client: "Claude Code", appID: nil),
            name: "Session \(agent)", working: true, front: front
        )
    }

    private func surface() -> ControlSurfaceView {
        let surface = ControlSurfaceView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        surface.topInset = 40
        return surface
    }

    /// The layer counts down from the top; a view with no window is handed
    /// window coordinates, which count up.
    private func event(_ type: NSEvent.EventType, at point: NSPoint, in surface: ControlSurfaceView) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: NSPoint(x: point.x, y: surface.bounds.height - point.y), modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ) ?? NSEvent()
    }

    private func settle(_ surface: ControlSurfaceView) {
        if !Tokens.Motion.reduceMotion { RunLoop.main.run(until: Date() + Tokens.Motion.agentSheet.duration + 0.1) }
        surface.layoutSubtreeIfNeeded()
    }

    // MARK: - One marker

    /// A session acting on the page in front is one pill at the page's foot,
    /// with Take Over in it; nothing else at the foot says so a second time.
    func testAnAgentOnThePageInFrontIsOnePillWithTakeOver() throws {
        let surface = surface()
        surface.showActivity([shown("a", front: .working)]) { _, _ in }
        surface.layoutSubtreeIfNeeded()
        let markers = surface.subviews.filter { !($0 is ControlAgentPointer) }
        XCTAssertEqual(markers.count, 1, "more than one Luna Control marker over the page: \(markers)")
        let pill = try XCTUnwrap(surface.activityPills.first)
        XCTAssertFalse(pill.takeOver.isHidden, "the pill has no Take Over while its agent is on the page")
        XCTAssertEqual(pill.takeOver.title, "Take Over")

        surface.showActivity([shown("a", front: .paused)]) { _, _ in }
        XCTAssertEqual(pill.takeOver.title, "Hand Back", "a paused agent's pill does not offer the page back")
        XCTAssertFalse(pill.isWorking, "the spark runs while the user drives")

        surface.showActivity([shown("a")]) { _, _ in }
        XCTAssertTrue(pill.takeOver.isHidden, "Take Over stayed on a pill whose agent is not on the page in front")
    }

    func testTakeOverOnThePillReachesTheSurface() throws {
        let surface = surface()
        var toggled = 0
        surface.onToggleWorking = { toggled += 1 }
        var opened = 0
        surface.showActivity([shown("a", front: .working)]) { _, _ in opened += 1 }
        surface.layoutSubtreeIfNeeded()
        let pill = try XCTUnwrap(surface.activityPills.first)
        let centre = surface.convert(NSPoint(x: pill.takeOver.bounds.midX, y: pill.takeOver.bounds.midY), from: pill.takeOver)
        pill.mouseDown(with: event(.leftMouseDown, at: centre, in: surface))
        pill.mouseUp(with: event(.leftMouseUp, at: centre, in: surface))
        XCTAssertEqual(toggled, 1, "Take Over on the pill did not reach the surface")
        XCTAssertEqual(opened, 0, "Take Over also opened the list")
        pill.takeOver.performClick(nil)
        XCTAssertEqual(toggled, 2, "Take Over does not answer an accessibility press")
    }

    // MARK: - Clicks

    /// Only the pill's own shape takes the pointer: beside it, and in the
    /// corners of its frame outside the round ends, the page gets the click.
    func testOnlyThePillsShapeTakesClicks() throws {
        let surface = surface()
        var opened = 0
        surface.showActivity([shown("a", front: .working)]) { _, _ in opened += 1 }
        surface.layoutSubtreeIfNeeded()
        let pill = try XCTUnwrap(surface.activityPills.first)
        let window = { (point: NSPoint) in NSPoint(x: point.x, y: surface.bounds.height - point.y) }
        XCTAssertTrue(surface.hitTest(window(NSPoint(x: pill.frame.midX, y: pill.frame.midY))) === pill)
        XCTAssertNil(surface.hitTest(window(NSPoint(x: pill.frame.minX + 1, y: pill.frame.minY + 1))), "the pill's corner ate a click")
        XCTAssertNil(surface.hitTest(window(NSPoint(x: pill.frame.midX, y: pill.frame.minY - 4))), "above the pill ate a click")
        XCTAssertNil(surface.hitTest(window(NSPoint(x: surface.bounds.midX, y: pill.frame.midY))), "the page's foot ate a click")

        let middle = NSPoint(x: pill.frame.minX + pill.frame.height, y: pill.frame.midY)
        pill.mouseDown(with: event(.leftMouseDown, at: middle, in: surface))
        pill.mouseUp(with: event(.leftMouseUp, at: middle, in: surface))
        XCTAssertEqual(opened, 1, "a plain click on the pill did not open its list")
    }

    // MARK: - Moving it

    /// Dragged towards the top leading corner and let go, the pill lands in
    /// that corner under the bar, Luna keeps the corner, and the drag was not
    /// a click.
    func testDraggingThePillSnapsItToTheNearestCornerAndKeepsIt() throws {
        let surface = surface()
        var opened = 0
        var toggled = 0
        surface.onToggleWorking = { toggled += 1 }
        surface.showActivity([shown("a", front: .working), shown("b")]) { _, _ in opened += 1 }
        surface.layoutSubtreeIfNeeded()
        let pill = try XCTUnwrap(surface.activityPills.first)
        // Picked up by Take Over, which a drag must not press.
        let start = surface.convert(NSPoint(x: pill.takeOver.bounds.midX, y: pill.takeOver.bounds.midY), from: pill.takeOver)
        pill.mouseDown(with: event(.leftMouseDown, at: start, in: surface))
        pill.mouseDragged(with: event(.leftMouseDragged, at: NSPoint(x: start.x - 200, y: start.y - 100), in: surface))
        pill.mouseDragged(with: event(.leftMouseDragged, at: NSPoint(x: 300, y: 150), in: surface))
        surface.layoutSubtreeIfNeeded()
        XCTAssertLessThan(pill.frame.midX, surface.bounds.maxX - 300, "the pill did not follow the pointer")
        pill.mouseUp(with: event(.leftMouseUp, at: NSPoint(x: 300, y: 150), in: surface))
        settle(surface)

        XCTAssertEqual(opened, 0, "the drag opened the list")
        XCTAssertEqual(toggled, 0, "the drag pressed Take Over")
        XCTAssertEqual(surface.pillCorner, .topLeading)
        XCTAssertEqual(ControlPillCorner.stored, .topLeading, "the corner was not kept")
        let gap = Tokens.Metric.chromeGapWide
        XCTAssertEqual(pill.frame.minX, gap, accuracy: 1, "the pill is not in the leading corner")
        XCTAssertEqual(pill.frame.minY, surface.topInset + gap, accuracy: 1, "the pill is not under the bar")
        let other = surface.activityPills[1]
        XCTAssertEqual(other.frame.minX, gap, accuracy: 1, "the second pill stayed behind")
        XCTAssertEqual(other.frame.minY - pill.frame.maxY, Tokens.Metric.chromeGap, accuracy: 1, "the pills do not stack down")

        // Another window's layer starts in the kept corner.
        let next = self.surface()
        next.showActivity([shown("c")]) { _, _ in }
        next.layoutSubtreeIfNeeded()
        let placed = try XCTUnwrap(next.activityPills.first)
        XCTAssertEqual(placed.frame.minX, gap, accuracy: 1)
        XCTAssertEqual(placed.frame.minY, next.topInset + gap, accuracy: 1)
    }

    /// In a top corner the pill stands under whatever drops from the top in
    /// its column: the find field in the trailing one.
    func testATopCornerPillStandsUnderTheFindField() throws {
        ControlPillCorner.stored = .topTrailing
        let surface = surface()
        surface.showFindBar(FindBarView())
        surface.showActivity([shown("a")]) { _, _ in }
        settle(surface)
        let pill = try XCTUnwrap(surface.activityPills.first)
        let field = surface.findBarTopConstant(shown: true) + Tokens.Metric.capsuleHeight
        XCTAssertGreaterThanOrEqual(pill.frame.minY, field + Tokens.Metric.chromeGap - 0.5, "the pill is over the find field")
        XCTAssertEqual(pill.frame.maxX, surface.bounds.maxX - Tokens.Metric.chromeGapWide, accuracy: 1)
    }
}
