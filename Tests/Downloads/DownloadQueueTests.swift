//
//  DownloadQueueTests.swift
//  LunaTests
//
//  Three downloads at a time, the rest parked with their resume data and
//  started in the order they arrived; and a pause that picks up from the byte
//  it stopped at. Real WebKit downloads against `DownloadTestServer`.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class DownloadQueueTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    /// The pages downloads start from; a download is not kept alive by its web view.
    private var webViews: [WKWebView] = []
    private var managers: [DownloadManager] = []
    /// Resuming goes through the cookies of the item's Space, so every
    /// download here has a session behind it, as in the app.
    private var session: BrowserSession?

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        session = try await BrowserSession.restored(store: store)
    }

    override func tearDown() async throws {
        // Nothing left downloading into the next test.
        for manager in managers { await manager.flush(timeout: .seconds(1)) }
        managers = []
        webViews = []
        session?.tearDown()
        session = nil
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        try? FileManager.default.removeItem(at: directory)
    }

    func testFourthDownloadIsQueuedWithResumeData() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let manager = makeManager()
        var running: [DownloadItem] = []
        for _ in 0 ..< DownloadQueue.defaultCap {
            try await running.append(start(server.url, with: manager))
        }
        try await until { running.allSatisfy { $0.destination != nil } }

        let fourth = try await start(server.url, with: manager)
        try await until { fourth.state == .queued }

        XCTAssertEqual(fourth.state, .queued)
        XCTAssertNotNil(fourth.destination, "a queued download has no file to come back to")
        XCTAssertNotNil(fourth.resumeData, "a queued download lost its place")
        XCTAssertEqual(running.map(\.state), Array(repeating: .inProgress, count: running.count))
    }

    func testFinishingOnePromotesTheOldestQueued() async throws {
        // 20 MB paced at about 5 MB/s: four seconds for the queue to form
        // behind the first, and for the second to still be running after.
        // The second resumes with a `Range`, paced too: unpaced it could
        // finish between two polls and read as never having taken the slot.
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        server.pacesRanges = true
        let manager = makeManager()
        manager.queue.cap = 1

        let first = try await start(server.url, with: manager)
        try await until { first.destination != nil }
        let older = try await start(server.url, with: manager)
        try await until { older.state == .queued }
        let newer = try await start(server.url, with: manager)
        try await until { newer.state == .queued }
        XCTAssertEqual(first.state, .inProgress, "the first finished before the queue formed; the test proves nothing")

        try await until(seconds: 20) { first.state == .finished && older.state != .queued }

        XCTAssertEqual(older.state, .inProgress, "the oldest queued download did not take the free slot")
        XCTAssertEqual(newer.state, .queued, "the newer one jumped the queue or ran over the cap")
    }

    /// A row whose turn comes with nothing to start from (a POST, not kept
    /// across a quit, whose bytes are gone) says it stopped, rather than
    /// waiting for good where Retry cannot reach it.
    func testAQueuedDownloadThatCannotStartStopsWaiting() throws {
        let session = try XCTUnwrap(session)
        let manager = makeManager()
        let item = DownloadItem(request: nil, pageURL: nil, filename: "form.pdf", spaceID: session.activeSpaceID, session: session)
        item.queue(resumeData: nil)
        manager.add(item)
        manager.queue.park(item.id)

        manager.promote()

        XCTAssertNotEqual(item.state, .queued)
    }

    /// No strong validator means the bytes cannot be continued, so parking it
    /// would throw them away. It runs, over the cap.
    func testUnresumableDownloadRunsOverTheCap() async throws {
        let server = try DownloadTestServer(etag: nil)
        defer { server.stop() }
        try await server.ready()
        let manager = makeManager()
        var items: [DownloadItem] = []
        for _ in 0 ... DownloadQueue.defaultCap {
            try await items.append(start(server.url, with: manager))
        }
        try await until { items.allSatisfy { $0.destination != nil } }
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(items.map(\.state), Array(repeating: .inProgress, count: items.count))
        XCTAssertEqual(manager.running, DownloadQueue.defaultCap + 1)
    }

    func testPauseThenResumeContinuesFromTheSameByte() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let manager = makeManager()
        let item = try await start(server.url, with: manager)
        try await until { (item.progress?.completedUnitCount ?? 0) > 2_000_000 }

        manager.pause(item)
        try await until { item.state == .paused }
        XCTAssertEqual(item.state, .paused)
        XCTAssertNotNil(item.resumeData, "pausing threw the resume data away")
        let partial = try XCTUnwrap(item.partialURL)
        let onDisk = try fileSize(partial)
        XCTAssertGreaterThan(onDisk, 0)

        manager.retry(item)
        try await until(seconds: 20) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        let resumed = try XCTUnwrap(server.requests.last)
        XCTAssertEqual(resumed["range"], "bytes=\(onDisk)-", "Resume did not continue from the bytes on disk")
        let bytes = try Data(contentsOf: XCTUnwrap(item.destination))
        XCTAssertEqual(bytes.count, server.size)
        XCTAssertTrue(bytes.enumerated().allSatisfy { $0.element == DownloadTestServer.byte(at: $0.offset) })
    }

    // MARK: - Helpers

    private func makeManager() -> DownloadManager {
        let manager = DownloadManager()
        managers.append(manager)
        return manager
    }

    private func start(_ url: URL, with manager: DownloadManager) async throws -> DownloadItem {
        let session = try XCTUnwrap(session)
        let spaceID = session.activeSpaceID
        let webView = WebViewFactory.makeWebView(dataStore: session.dataStore(forSpace: spaceID))
        webViews.append(webView)
        let download = await webView.startDownload(using: URLRequest(url: url))
        return manager.begin(download, inSpace: spaceID, session: session)
    }

    private func fileSize(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes[.size] as? NSNumber)?.intValue ?? 0
    }

    private func until(seconds: Double = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }
}
