//
//  MemoryTelemetryTests.swift
//  LunaTests
//
//  The memory log line, and the report it is made from.
//

@testable import BrowserKit
import XCTest
@testable import Luna

@MainActor
final class MemoryTelemetryTests: XCTestCase {

    private var directory: URL!
    private var sessions: [BrowserSession] = []

    override func setUpWithError() throws {
        directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        for session in sessions { session.tearDown() }
        sessions = []
        try? FileManager.default.removeItem(at: directory)
    }

    private static let megabyte: UInt64 = 1_048_576

    /// Two tabs share a process (a pop-up and its opener do): the sum counts
    /// it once, or the tabs' total would be more than they use.
    private static let report = MemoryReport(
        luna: 173 * megabyte,
        tabs: [
            .init(pid: 4512, host: "mail.google.com", footprint: 689 * megabyte),
            .init(pid: 4520, host: "example.com", footprint: 23 * megabyte),
            .init(pid: 4520, host: "example.org", footprint: 23 * megabyte),
            .init(pid: 4600, host: nil, footprint: nil)
        ]
    )

    func testTheLineNamesEachTabAndCountsASharedProcessOnce() {
        XCTAssertEqual(
            MemoryTelemetry.line(for: Self.report),
            "luna 173 MB, tabs 712 MB in 3 processes: "
                + "4512 mail.google.com 689 MB, 4520 example.com 23 MB, 4520 example.org 23 MB, 4600 - ?"
        )
    }

    func testWithoutHostsTheLineKeepsThePidsAndSizes() {
        XCTAssertEqual(
            MemoryTelemetry.line(for: Self.report, showingHosts: false),
            "luna 173 MB, tabs 712 MB in 3 processes: 4512 689 MB, 4520 23 MB, 4520 23 MB, 4600 ?"
        )
    }

    /// Extension backgrounds are most of Luna's memory with a leaking
    /// extension, so the line names each process and the extensions in it.
    func testTheLineNamesEachExtensionProcess() {
        var report = Self.report
        report.extensions = [
            .init(pid: 90532, extensionIDs: ["nngceckbapebfimnlniiiahkandclblb"], footprint: 1056 * Self.megabyte),
            .init(pid: 90540, extensionIDs: ["aaaa", "bbbb"], footprint: nil)
        ]
        XCTAssertTrue(
            MemoryTelemetry.line(for: report, showingHosts: false).hasSuffix(
                "4600 ?; extensions 1056 MB: 90532 nngceckbapebfimnlniiiahkandclblb 1056 MB, 90540 aaaa+bbbb ?"
            )
        )
    }

    func testASessionWithNoLiveTabsReportsLunaAlone() async throws {
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        let session = try await BrowserSession.restored(store: store)
        sessions.append(session)
        let space = try XCTUnwrap(session.spaces.first).id
        // A tab that was never woken has no controller, so nothing to measure.
        session.persistAll(session.list.insert(
            Tab(spaceID: space, kind: .today, url: URL(string: "https://example.com/")!, title: "Cold", order: 0)
        ))

        let report = MemoryTelemetry.snapshot(session: session)
        XCTAssertTrue(report.tabs.isEmpty)
        XCTAssertEqual(report.tabsTotal, 0)
        XCTAssertGreaterThan(try XCTUnwrap(report.luna), 0)
        XCTAssertTrue(MemoryTelemetry.line(for: report).hasSuffix("tabs 0 MB in 0 processes"))
    }
}
