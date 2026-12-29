//
//  SplitContentViewTests.swift
//  LunaTests
//
//  §10's split on a real window's card: `render()` puts both pages side by side, a
//  divider drag resizes them live and writes the shares back once, and a click in a
//  pane asks for that pane's focus.
//

import AppKit
import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class SplitContentViewTests: XCTestCase {

    private var directory: URL!
    private var session: BrowserSession!
    private var controller: BrowserWindowController!
    private var window: BrowserWindow!

    override func setUp() async throws {
        directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
        session = try await BrowserSession.restored(store: BrowserStore(path: directory.appending(path: "luna.sqlite")))
        controller = BrowserWindowController(remembersFrame: false)
        window = BrowserWindow(session: session, controller: controller)
        session.setKeyWindow(window.id)
    }

    override func tearDown() async throws {
        window.close()
        controller.close()
        try? FileManager.default.removeItem(at: directory)
    }

    func testRenderPutsBothPagesSideBySideOnTheCard() throws {
        let left = session.newTab(url: nil)
        let right = session.newTab(url: nil)
        session.activateTab(left, inWindow: window.id)
        session.makeSplit(with: right, beside: left)

        window.render()
        let split = try XCTUnwrap(splitView())
        split.layoutSubtreeIfNeeded()

        XCTAssertEqual(split.panes.map(\.tabID), [left, right])
        let pages = try [left, right].map { try XCTUnwrap(session.controller(for: $0)?.webView) }
        for (pane, page) in zip(split.panes, pages) {
            XCTAssertTrue(page.isDescendant(of: pane), "a pane is not showing its own page")
            // Each pane's own bar stands over its page (§10, "Pane bars").
            XCTAssertEqual(page.frame.size, NSSize(width: pane.bounds.width, height: pane.bounds.height - PaneBar.height))
            XCTAssertNotNil(pane.barSlot.subviews.first as? PaneBar, "a pane has no bar")
        }
        XCTAssertEqual(split.panes[0].frame.maxX + Tokens.Metric.hairline, split.panes[1].frame.minX)
        XCTAssertEqual(split.panes[0].frame.width, split.panes[1].frame.width, accuracy: 1)
        XCTAssertEqual(split.focusedTabID, right)
    }

    func testLeavingTheSplitPutsTheLonePageBackOnTheCard() throws {
        let left = session.newTab(url: nil)
        let right = session.newTab(url: nil)
        let other = session.newTab(url: nil)
        session.activateTab(left, inWindow: window.id)
        session.makeSplit(with: right, beside: left)
        window.render()

        session.activateTab(other, inWindow: window.id)
        window.render()

        XCTAssertNil(splitView(), "the split stayed on the card")
        let page = try XCTUnwrap(session.controller(for: other)?.webView)
        XCTAssertNotNil(page.window, "the lone page is not on screen")
    }

    func testDraggingTheDividerResizesLiveAndWritesTheSharesOnce() throws {
        let (split, host) = standaloneSplit(width: 1001)
        var written: [[Double]] = []
        split.onFractionsChange = { _, fractions in written.append(fractions) }
        let divider = try XCTUnwrap(split.subviews.compactMap { $0 as? SplitDividerView }.first)
        let start = split.convert(NSPoint(x: divider.frame.midX, y: 300), to: nil)

        divider.mouseDown(with: mouse(.leftMouseDown, at: start, in: host))
        divider.mouseDragged(with: mouse(.leftMouseDragged, at: NSPoint(x: start.x + 100, y: start.y), in: host))

        XCTAssertEqual(split.panes[0].frame.width, 600, "the drag did not resize live")
        XCTAssertTrue(written.isEmpty, "the shares were written before the divider was let go")

        divider.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: start.x + 100, y: start.y), in: host))

        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(written.first?.first ?? 0, 0.6, accuracy: 1e-9)
    }

    func testAClickInTheOtherPaneAsksForItsFocus() throws {
        let (split, host) = standaloneSplit(width: 1001)
        var asked: [UUID] = []
        split.onFocusRequest = { asked.append($0) }
        let rightPane = split.panes[1]
        let inside = split.convert(NSPoint(x: rightPane.frame.midX, y: 300), to: nil)
        let onFocused = split.convert(NSPoint(x: split.panes[0].frame.midX, y: 300), to: nil)

        split.focusPane(under: mouse(.leftMouseDown, at: onFocused, in: host))
        split.focusPane(under: mouse(.leftMouseDown, at: inside, in: host))

        XCTAssertEqual(asked, [rightPane.tabID].compactMap { $0 }, "the focused pane asked again, or the other did not ask")
    }

    // MARK: - Helpers

    private func splitView() -> SplitContentView? {
        func find(_ view: NSView) -> SplitContentView? {
            (view as? SplitContentView) ?? view.subviews.lazy.compactMap(find).first
        }
        return controller.window?.contentView.flatMap(find)
    }

    /// A split of two plain views in a window of its own, focused on the left pane.
    private func standaloneSplit(width: CGFloat) -> (SplitContentView, NSWindow) {
        let host = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: width, height: 600),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        host.isReleasedWhenClosed = false
        let split = SplitContentView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        host.contentView = split
        let tabs = [UUID(), UUID()]
        let model = Split(spaceID: UUID(), tabIDs: tabs)!
        split.show(model, pages: [tabs[0]: NSView(), tabs[1]: NSView()], focused: tabs[0])
        split.layoutSubtreeIfNeeded()
        addTeardownBlock { host.close() }
        return (split, host)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
    }
}
