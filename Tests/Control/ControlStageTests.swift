//
//  ControlStageTests.swift
//  LunaTests
//
//  Trusted input through the whole service: a click on an agent's tab the
//  user is not looking at reaches the page as a person's, the tab the user
//  is looking at is refused, and nothing of the user's moves. The stage on
//  its own is `BrowserKit/Tests/ControlStageTests`; this is the wiring.
//
//  Run with the user away: it drives a real session in the host app.
//

import AppKit
import BrowserKit
import LunaControl
import WebKit
import XCTest
@testable import Luna

@MainActor
final class ControlStageTests: XCTestCase {

    private var directory: URL!
    private var defaults: UserDefaults!
    /// `ControlService` holds its session weakly (a window owns it), so a
    /// test that drops the session gets "Luna has no window open" from every
    /// call and passes or fails on that alone.
    private var session: BrowserSession?
    private let client = ControlClient(rawName: "example-agent")
    /// A button that counts only trusted clicks.
    private let page = URL(string: "data:text/html," + """
    <button style="width:200px;height:80px" onclick="if(event.isTrusted)document.title='trusted'">Go</button>
    """.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)!

    override func setUpWithError() throws {
        directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
        // Fixed and emptied, for the reason in `ControlSafetyTests.setUpWithError`.
        defaults = UserDefaults(suiteName: "luna.tests.ControlStageTests")
        defaults.removePersistentDomain(forName: "luna.tests.ControlStageTests")
        defaults.set(ControlMode.allowAll.rawValue, forKey: ControlService.modeKey)
    }

    override func tearDownWithError() throws {
        session = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeService() async throws -> (ControlService, BrowserSession) {
        let store = try BrowserStore(path: directory.appending(path: "luna.sqlite"))
        try await store.seedIfEmpty()
        let session = try await BrowserSession.restored(store: store)
        self.session = session
        let service = ControlService(session: session, defaults: defaults, auditURL: directory.appending(path: "a.jsonl"))
        return (service, session)
    }

    private func text(_ result: ControlResult) -> String {
        result.content.compactMap { if case let .text(text) = $0 { text } else { nil } }.joined()
    }

    func testTrustedClickOnAgentTab() async throws {
        let (service, session) = try await makeService()
        _ = await service.perform(ControlCall(.openTab(page)), client)
        let id = try XCTUnwrap(session.allTabs(includeArchived: false).first { $0.url.scheme == "data" }?.id)
        let webView = try XCTUnwrap(session.controller(for: id)?.webView)
        XCTAssertNil(webView.window, "an agent's new tab should not be on screen")

        let result = await service.perform(ControlCall(.click(.point(x: 100, y: 40), clickCount: 1)), client)
        XCTAssertFalse(result.isError, text(result))
        XCTAssertTrue(text(result).contains("trusted: true"), text(result))
        XCTAssertEqual(webView.title, "trusted")
        XCTAssertNil(webView.window, "the stage kept the tab")
        XCTAssertNotNil(session.controlledTabs[id], "the tab the agent used is not outlined")
    }

    /// Looking at the agent's tab lets the user watch it work; Take Over,
    /// which pauses the agent, is what stops it, and a Stop ends the call
    /// that was waiting.
    func testViewingTabLetsTheAgentWorkUntilTakenOver() async throws {
        let (service, session) = try await makeService()
        _ = await service.perform(ControlCall(.openTab(page)), client)
        let id = try XCTUnwrap(session.allTabs(includeArchived: false).first { $0.url.scheme == "data" }?.id)
        session.activateTab(id)

        let watched = await service.perform(ControlCall(.click(.point(x: 100, y: 40), clickCount: 1)), client)
        XCTAssertFalse(watched.isError, text(watched))

        service.pause(client: client.session)
        let taken = Task { await service.perform(ControlCall(.click(.point(x: 100, y: 40), clickCount: 1)), client) }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(service.pausedCalls[client.session]?.count, 1, "the paused call did not wait")
        service.stop(client: client.session)
        let stopped = await taken.value
        XCTAssertTrue(stopped.isError)
        XCTAssertTrue(text(stopped).contains("stopped"), text(stopped))
    }

    /// Take Over on the agent's pill, pressed twice: Take Over holds the
    /// agent's next call, and Hand Back lets that same call through.
    func testTakeOverThenHandBackFromThePill() async throws {
        let (service, session) = try await makeService()
        let controller = BrowserWindowController(remembersFrame: false)
        session.hostWindow = controller.window
        controller.window?.orderFront(nil)
        defer { controller.window?.close() }
        service.connectedSessions.insert(client.session)
        _ = await service.perform(ControlCall(.openTab(page)), client)
        let id = try XCTUnwrap(session.allTabs(includeArchived: false).first { $0.url.scheme == "data" }?.id)
        session.activateTab(id)
        service.refreshSurface()

        let pill = try XCTUnwrap(controller.controlSurface.activityPills.first, "no pill on the agent's page")
        XCTAssertFalse(pill.takeOver.isHidden, "the pill on the agent's page has no Take Over")
        clickTakeOver(on: pill)
        let waiting = Task { await service.perform(ControlCall(.click(.point(x: 100, y: 40), clickCount: 1)), client) }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(service.pausedCalls[client.session]?.count, 1, "the agent was not held while taken over")

        let paused = try XCTUnwrap(controller.controlSurface.activityPills.first, "the pill went with the pause")
        XCTAssertEqual(paused.takeOver.title, "Hand Back")
        clickTakeOver(on: paused)
        let resumed = await waiting.value
        XCTAssertFalse(resumed.isError, "Hand Back did not let the waiting call through: \(text(resumed))")
        XCTAssertEqual(controller.controlSurface.activityPills.first?.takeOver.title, "Take Over")

        // Done with the tab: Take Over goes, though the client is still connected.
        session.setControlled(false, tab: id, face: ControlFace(appID: nil))
        service.refreshSurface()
        let after = controller.controlSurface.activityPills.first
        XCTAssertTrue(after?.takeOver.isHidden ?? true, "Take Over stayed on a page the agent had finished with")
    }

    /// A click as the pointer makes one, on Take Over: the pill takes it,
    /// being the shape the pointer is over, and sends it on.
    private func clickTakeOver(on pill: ControlActivityPill) {
        guard let window = pill.window else { return XCTFail("the pill is in no window") }
        window.contentView?.layoutSubtreeIfNeeded()
        let button = pill.takeOver
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return XCTFail("no events") }
        let local = window.contentView?.superview?.convert(point, from: nil) ?? point
        XCTAssertTrue(window.contentView?.hitTest(local) === pill, "the click does not land on the pill")
        pill.mouseDown(with: down)
        pill.mouseUp(with: up)
    }

    /// After a relaunch the client's folder is still its own: work on a tab
    /// already in it sparks the folder, not only the tab.
    func testAFolderFromBeforeARelaunchSparksWhenItsTabIsUsed() async throws {
        let (first, session) = try await makeService()
        _ = await first.perform(ControlCall(.openTab(page)), client)
        let folder = try XCTUnwrap(first.folders[client.session])
        let id = try XCTUnwrap(session.allTabs(includeArchived: false).first { $0.url.scheme == "data" }?.id)
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertFalse(session.controlledGroupIDs.contains(folder))

        let relaunched = ControlService(session: session, defaults: defaults, auditURL: directory.appending(path: "b.jsonl"))
        let scrolled = await relaunched.perform(
            ControlCall(tab: relaunched.number(id), .scroll(.down, amount: 1, target: nil)), client
        )
        XCTAssertFalse(scrolled.isError, text(scrolled))
        XCTAssertEqual(relaunched.folders[client.session], folder, "the folder was not taken back")
        XCTAssertTrue(session.controlledGroupIDs.contains(folder), "the folder did not spark")
        withExtendedLifetime(first) {}
    }

    /// Closing the agent's folder takes its outline and its face with it.
    func testClosingTheFolderTakesItsOutline() async throws {
        let (service, session) = try await makeService()
        let claude = ControlClient(rawName: "claude-code")
        _ = await service.perform(ControlCall(.openTab(page)), claude)
        let folder = try XCTUnwrap(service.folders[claude.session])
        let sidebar = SidebarViewController(session: session, windowID: UUID())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 700), styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = sidebar.view
        window.orderFront(nil)
        defer { window.close() }
        let token = session.addChangeObserver { sidebar.refresh() }
        sidebar.refresh()
        sidebar.view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(sidebar.list.controlPlates[folder]?.alphaValue, 1, "the folder has no outline")
        session.closeGroup(folder)
        try await Task.sleep(for: .milliseconds(800))
        sidebar.view.layoutSubtreeIfNeeded()
        XCTAssertNil(session.controlFaces[folder], "the closed folder kept its face")
        XCTAssertTrue(sidebar.list.controlPlates.isEmpty, "the closed folder's outline stayed")
        withExtendedLifetime(token) {}
    }

    func testNoFocusOrWindowMoves() async throws {
        let (service, _) = try await makeService()
        let keyWindow = NSApp.keyWindow
        let firstResponder = keyWindow?.firstResponder
        let active = NSApp.isActive
        let pointer = NSEvent.mouseLocation
        var frames: [Int: NSRect] = [:]
        for window in NSApp.windows where window.isVisible { frames[window.windowNumber] = window.frame }

        let opened = await service.perform(ControlCall(.openTab(page)), client)
        XCTAssertFalse(opened.isError, text(opened))
        let clicked = await service.perform(ControlCall(.click(.point(x: 100, y: 40), clickCount: 1)), client)
        XCTAssertFalse(clicked.isError, text(clicked))
        // Cmd+W reaches the page, never the menu that would close the user's tab.
        let keyed = await service.perform(ControlCall(.key("cmd+a cmd+w")), client)
        XCTAssertFalse(keyed.isError, text(keyed))
        let read = await service.perform(ControlCall(.pageText), client)
        XCTAssertFalse(read.isError, text(read))

        XCTAssertEqual(NSApp.keyWindow, keyWindow)
        XCTAssertTrue(NSApp.keyWindow?.firstResponder === firstResponder)
        XCTAssertEqual(NSApp.isActive, active)
        XCTAssertEqual(NSEvent.mouseLocation, pointer)
        for window in NSApp.windows where frames[window.windowNumber] != nil {
            XCTAssertEqual(window.frame, frames[window.windowNumber], "a window of the user's moved")
        }
        XCTAssertFalse(NSApp.windows.contains { $0 is ControlStageWindow && $0.isVisible }, "a stage was left up")
    }

    /// Its `<main>` reads `waiting` until an animation frame runs.
    private let revealing = URL(string: "data:text/html," + """
    <main>waiting</main><script>requestAnimationFrame(() => {
    document.querySelector('main').textContent = 'revealed ' + document.visibilityState })</script>
    """.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)!

    /// A tab the agent opened is in no window, so the page is hidden to
    /// itself and gets no animation frames; React's streamed Suspense
    /// content waits on one. Reading the page catches it up first.
    func testPageTextSeesWhatAnAnimationFrameReveals() async throws {
        let (service, session) = try await makeService()
        _ = await service.perform(ControlCall(.openTab(revealing)), client)
        let id = try XCTUnwrap(session.allTabs(includeArchived: false).first { $0.url.scheme == "data" }?.id)
        let webView = try XCTUnwrap(session.controller(for: id)?.webView)

        let read = await service.perform(ControlCall(.pageText), client)
        XCTAssertFalse(read.isError, text(read))
        XCTAssertTrue(text(read).contains("revealed visible"), text(read))
        XCTAssertNil(webView.window, "the stage kept the tab")
        XCTAssertFalse(NSApp.windows.contains { $0 is ControlStageWindow && $0.isVisible }, "a stage was left up")
    }

    /// A background tab of the user's that an agent reads is left as it is:
    /// only tabs in an agent's folder are lent to a stage to draw.
    func testPageTextLeavesTheUsersBackgroundTabHidden() async throws {
        let (service, session) = try await makeService()
        let users = session.newTab(url: revealing)
        session.newTab(url: nil)
        let webView = try XCTUnwrap(session.controller(for: users)?.webView)
        XCTAssertNil(webView.window)

        let read = await service.perform(ControlCall(tab: service.number(users), .pageText), client)
        XCTAssertFalse(read.isError, text(read))
        XCTAssertTrue(text(read).contains("waiting"), "the user's tab was staged: \(text(read))")
        XCTAssertFalse(text(read).contains(ControlService.hiddenNote), text(read))
        XCTAssertNil(session.tab(users)?.groupID, "reading the tab moved it")
    }

    /// A phone-sized agent tab while the user watches something else: only
    /// that tab's web view changes, and a tab the user has on screen is refused.
    func testViewportResizeLeavesUserWindowFrame() async throws {
        let (service, session) = try await makeService()
        var frames: [Int: NSRect] = [:]
        for window in NSApp.windows where window.isVisible { frames[window.windowNumber] = window.frame }
        let userTab = session.activeTabID
        let userView = userTab.flatMap { session.controller(for: $0)?.webView }
        let userFrame = userView?.frame

        _ = await service.perform(ControlCall(.openTab(page)), client)
        let id = try XCTUnwrap(session.allTabs(includeArchived: false).first { $0.url.scheme == "data" }?.id)
        let webView = try XCTUnwrap(session.controller(for: id)?.webView)
        let phone = await service.perform(ControlCall(.viewport(.init(width: 390, height: 844))), client)
        XCTAssertFalse(phone.isError, text(phone))
        XCTAssertEqual(webView.frame.size, NSSize(width: 390, height: 844))
        XCTAssertNil(webView.window)
        for window in NSApp.windows where frames[window.windowNumber] != nil {
            XCTAssertEqual(window.frame, frames[window.windowNumber], "a window of the user's changed size")
        }
        XCTAssertEqual(userView?.frame, userFrame, "the user's tab changed size")

        if let userTab {
            let refused = await service.perform(
                ControlCall(tab: service.number(userTab), .viewport(.init(width: 390, height: 844))), client
            )
            XCTAssertTrue(refused.isError, text(refused))
            XCTAssertEqual(userView?.frame, userFrame)
        }
        session.activateTab(id)
        let shown = await service.perform(ControlCall(tab: service.number(id), .viewport(nil)), client)
        XCTAssertTrue(shown.isError, "a tab on the user's screen keeps their window's size")
    }
}

extension ControlStageTests {

    /// Every call goes into the activity list as it starts and is marked when
    /// it ends, and the pill stays up for a moment after.
    func testACallIsListedAsActivity() async throws {
        let (service, _) = try await makeService()
        _ = await service.perform(ControlCall(.openTab(page)), client)
        let entry = try XCTUnwrap(service.activity.first)
        XCTAssertEqual(entry.title, ControlActivity.title(of: .openTab(page)))
        XCTAssertEqual(entry.state, .done)
        XCTAssertEqual(service.shownActivity.map(\.entry.id), [entry.id], "the pill went the moment the call ended")
    }
}

extension ControlStageTests {

    /// Close Folder and Tabs from the folder's menu takes the outline away
    /// by itself: nothing forces a layout pass after it, as nothing does in
    /// the window, so the outline must not wait for a click on the column.
    func testClosingTheFolderTakesItsOutlineWithNoFurtherPass() async throws {
        let (service, session) = try await makeService()
        let claude = ControlClient(rawName: "claude-code")
        _ = await service.perform(ControlCall(.openTab(page)), claude)
        let folder = try XCTUnwrap(service.folders[claude.session])
        let sidebar = SidebarViewController(session: session, windowID: UUID())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 700), styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = sidebar.view
        window.orderFront(nil)
        defer { window.close() }
        let token = session.addChangeObserver { sidebar.refresh() }
        sidebar.refresh()
        try await Task.sleep(for: .milliseconds(500))
        let plate = try XCTUnwrap(sidebar.list.controlPlates[folder], "the folder has no outline")
        session.closeGroup(folder)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertTrue(plate.superview == nil || plate.alphaValue < 0.01, "the closed folder's outline stayed until the next pass")
        withExtendedLifetime(token) {}
    }
}
