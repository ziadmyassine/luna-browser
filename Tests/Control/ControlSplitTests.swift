//
//  ControlSplitTests.swift
//  LunaTests
//
//  Luna Control with a split open: `tabs_list` says which tabs share a split
//  and which pane has focus, and a call that names no tab acts on the focused
//  pane, because that is what `activeTabID` means once a split is selected.
//

import BrowserKit
import LunaControl
import XCTest
@testable import Luna

@MainActor
final class ControlSplitTests: XCTestCase {

    private var directory: URL!
    private let client = ControlClient(rawName: "example-agent")

    override func setUpWithError() throws {
        directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func session() async throws -> BrowserSession {
        let store = try BrowserStore(path: directory.appending(path: "luna.sqlite"))
        try await store.seedIfEmpty()
        return try await BrowserSession.restored(store: store)
    }

    /// Allow-all in a suite of its own, for the reason in `ControlServiceTests.makeService`.
    private func makeService(_ session: BrowserSession) -> ControlService {
        let defaults = UserDefaults(suiteName: "luna.tests.ControlSplitTests")
        defaults?.removePersistentDomain(forName: "luna.tests.ControlSplitTests")
        defaults?.set(ControlMode.allowAll.rawValue, forKey: ControlService.modeKey)
        return ControlService(
            session: session, defaults: defaults ?? .standard, auditURL: directory.appending(path: "activity.jsonl")
        )
    }

    private func text(_ result: ControlResult) -> String {
        result.content.compactMap { if case let .text(text) = $0 { text } else { nil } }.joined()
    }

    private func page(_ word: String) throws -> URL {
        try XCTUnwrap(URL(string: "data:text/html,%3Cp%3E\(word)%3C/p%3E"))
    }

    private func line(for id: UUID, in listing: String, service: ControlService) throws -> String {
        // Leading, since the other pane's id also appears in a split's note.
        let tag = "  [\(service.number(id))] "
        return try XCTUnwrap(listing.split(separator: "\n").first { $0.hasPrefix(tag) }.map(String.init), listing)
    }

    func testTabsListSaysWhichTabIsBesideAndWhichPaneHasFocus() async throws {
        let session = try await session()
        let left = session.newTab(url: try page("left"))
        let right = session.newTab(url: try page("right"))
        let alone = session.newTab(url: try page("alone"))
        XCTAssertNotNil(session.makeSplit(with: right, beside: left))
        let service = makeService(session)

        let listing = text(await service.perform(ControlCall(.listTabs), client))
        let leftLine = try line(for: left, in: listing, service: service)
        let rightLine = try line(for: right, in: listing, service: service)
        let aloneLine = try line(for: alone, in: listing, service: service)

        XCTAssertTrue(leftLine.contains("(split with [\(service.number(right))])"), leftLine)
        XCTAssertTrue(rightLine.contains("(split with [\(service.number(left))], focused)"), rightLine)
        XCTAssertFalse(aloneLine.contains("split"), aloneLine)

        session.activateTab(left)
        let after = text(await service.perform(ControlCall(.listTabs), client))
        XCTAssertTrue(try line(for: left, in: after, service: service).contains(", focused)"), after)
        XCTAssertFalse(try line(for: right, in: after, service: service).contains(", focused)"), after)
    }

    /// A call without a tab id, from a client that has used no tab yet, reads the
    /// focused pane, and follows focus when the user moves it to the other pane.
    func testTheCurrentTabIsTheFocusedPane() async throws {
        let session = try await session()
        let left = session.newTab(url: try page("leftpane"))
        let right = session.newTab(url: try page("rightpane"))
        XCTAssertNotNil(session.makeSplit(with: right, beside: left))
        XCTAssertEqual(session.activeTabID, right)

        let first = text(await makeService(session).perform(ControlCall(.pageText), client))
        XCTAssertTrue(first.contains("rightpane"), first)
        XCTAssertFalse(first.contains("leftpane"), first)

        session.activateTab(left)
        XCTAssertNotNil(session.split(containing: left), "focusing the other pane undid the split")
        let second = text(await makeService(session).perform(ControlCall(.pageText), client))
        XCTAssertTrue(second.contains("leftpane"), second)
    }
}
