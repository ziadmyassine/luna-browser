//
//  PaneBarTests.swift
//  LunaTests
//
//  The split view's per-pane bar: what a `PaneBarModel` puts on screen, and
//  that every control reports through its closure and asks for focus first.
//

import XCTest
@testable import Luna
@testable import BrowserKit

@MainActor
final class PaneBarTests: XCTestCase {

    private func bar(_ model: PaneBarModel = PaneBarModel()) -> PaneBar {
        let bar = PaneBar()
        bar.frame = NSRect(x: 0, y: 0, width: 640, height: PaneBar.height)
        bar.update(model)
        bar.layoutSubtreeIfNeeded()
        return bar
    }

    private func click(_ view: NSView) {
        let centre = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: centre, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ) ?? NSEvent()
            if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
        }
    }

    private func descendants<T: NSView>(of root: NSView, ofType type: T.Type) -> [T] {
        root.subviews.flatMap { view -> [T] in
            let own: [T] = (view as? T).map { [$0] } ?? []
            return own + descendants(of: view, ofType: type)
        }
    }

    /// A dynamic ink, resolved the way it would be drawn in light.
    private func resolved(_ colour: NSColor?) -> NSColor? {
        var out: NSColor?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            out = colour?.usingColorSpace(.sRGB)
        }
        return out
    }

    // MARK: - Size

    func testTheBarIsThePageBarsRowTall() {
        XCTAssertEqual(PaneBar.height, Tokens.Metric.pageBar)
        let bar = bar()
        for view in [bar.nav, bar.pill, bar.actions] {
            XCTAssertEqual(view.frame.midY, bar.bounds.midY, accuracy: 0.5, "\(view) is off the bar's centre line")
            XCTAssertEqual(view.frame.height, Tokens.Metric.urlPill.height, accuracy: 0.5)
        }
        XCTAssertLessThanOrEqual(bar.nav.frame.maxX, bar.pill.frame.minX - Tokens.Metric.chromeGapWide + 0.5)
        XCTAssertLessThanOrEqual(bar.pill.frame.maxX, bar.actions.frame.minX - Tokens.Metric.chromeGapWide + 0.5)
        XCTAssertEqual(bar.nav.frame.minX, Tokens.Metric.pageBarInset, accuracy: 0.5)
        XCTAssertEqual(bar.bounds.maxX - bar.actions.frame.maxX, Tokens.Metric.pageBarInset, accuracy: 0.5)
    }

    func testANarrowPaneShrinksTheAddressRatherThanOverlappingTheButtons() {
        let bar = bar()
        bar.frame.size.width = 300
        bar.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(bar.pill.frame.width, 0)
        XCTAssertGreaterThanOrEqual(bar.pill.frame.minX, bar.nav.frame.maxX)
        XCTAssertLessThanOrEqual(bar.pill.frame.maxX, bar.actions.frame.minX)
    }

    // MARK: - Model to view

    func testHistoryFollowsTheModel() {
        let bar = bar(PaneBarModel(canGoBack: false, canGoForward: false))
        let back = descendants(of: bar.nav, ofType: GlassButton.self)[0]
        XCTAssertFalse(back.isEnabled)
        XCTAssertFalse(bar.nav.showsForward)
        bar.update(PaneBarModel(canGoBack: true, canGoForward: true))
        XCTAssertTrue(back.isEnabled)
        XCTAssertTrue(bar.nav.showsForward)
    }

    func testReloadBecomesStopWhileLoading() {
        let bar = bar(PaneBarModel(isLoading: false))
        XCTAssertFalse(bar.pill.reload.isHidden)
        XCTAssertEqual(bar.pill.reload.accessibilityLabel(), "Reload")
        bar.update(PaneBarModel(isLoading: true, progress: 0.4))
        XCTAssertEqual(bar.pill.reload.accessibilityLabel(), "Stop")
        XCTAssertEqual(bar.pill.loadLine.fraction, 0.4, accuracy: 0.001, "the load line is not following progress")
    }

    func testTheAddressShowsTheURL() {
        let bar = bar(PaneBarModel(url: URL(string: "https://www.apple.com/mac/"), title: "Mac"))
        XCTAssertEqual(bar.pill.displayedURL, URL(string: "https://www.apple.com/mac/"))
        XCTAssertFalse(bar.pill.field.stringValue.isEmpty)
    }

    func testAnUnfocusedBarDimsItsAddress() {
        let bar = bar(PaneBarModel(isFocused: true))
        XCTAssertEqual(resolved(bar.pill.field.textColor), resolved(Tokens.Text.primary))
        bar.update(PaneBarModel(isFocused: false))
        XCTAssertEqual(resolved(bar.pill.field.textColor), resolved(Tokens.Text.secondary))
        bar.update(PaneBarModel(isFocused: true))
        XCTAssertEqual(resolved(bar.pill.field.textColor), resolved(Tokens.Text.primary))
    }

    // MARK: - Closures

    private final class Log {
        var calls: [String] = []
    }

    private func wired(_ model: PaneBarModel) -> (PaneBar, Log) {
        let bar = bar(model)
        let log = Log()
        bar.onFocusRequest = { log.calls.append("focus") }
        bar.onBack = { log.calls.append("back") }
        bar.onForward = { log.calls.append("forward") }
        bar.onReload = { log.calls.append("reload") }
        bar.onStop = { log.calls.append("stop") }
        bar.onSwap = { log.calls.append("swap") }
        bar.onClose = { log.calls.append("close") }
        bar.onHandOff = { anchor in
            XCTAssertTrue(anchor.view === bar.pill, "the command bar would grow from somewhere else")
            log.calls.append("handOff")
        }
        return (bar, log)
    }

    func testEveryControlReportsAfterAskingForFocus() {
        let (bar, log) = wired(PaneBarModel(canGoBack: true, canGoForward: true, isFocused: false))
        let chevrons = descendants(of: bar.nav, ofType: GlassButton.self)
        let actions = descendants(of: bar.actions, ofType: GlassButton.self)
        XCTAssertEqual(chevrons.count, 2)
        XCTAssertEqual(actions.count, 2)

        let steps: [(NSView, String)] = [
            (chevrons[0], "back"), (chevrons[1], "forward"), (bar.pill.reload, "reload"),
            (actions[0], "swap"), (actions[1], "close"), (bar.pill, "handOff")
        ]
        for (view, name) in steps {
            log.calls = []
            click(view)
            XCTAssertEqual(log.calls, ["focus", name], "\(name) did not report, or did not ask for focus first")
        }
    }

    func testStopReportsWhileLoading() {
        let (bar, log) = wired(PaneBarModel(isLoading: true, progress: 0.2))
        click(bar.pill.reload)
        XCTAssertEqual(log.calls, ["focus", "stop"])
    }

    func testAClickOnTheBarItselfAsksForFocus() {
        let (bar, log) = wired(PaneBarModel(isFocused: false))
        click(bar)
        XCTAssertEqual(log.calls, ["focus"])
    }

    func testTheSiteSettingsGlyphIsNotShownWithNothingBehindIt() {
        XCTAssertTrue(bar().pill.sliders.isHidden)
    }
}
