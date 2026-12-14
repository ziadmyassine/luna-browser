//
//  SegmentedDownloadTests.swift
//  LunaTests
//
//  The opt-in path that fetches one file as three `Range` requests, against
//  `DownloadTestServer`: the slices put back together byte for byte, a server
//  that ignores `Range` handed back to WebKit, the Space's own cookies, a
//  crashed download continued from the bytes on disk, a pause, and the speed
//  limit.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class SegmentedDownloadTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    private var webViews: [WKWebView] = []
    private var managers: [DownloadManager] = []
    private var session: BrowserSession?

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        UserDefaults.standard.set(true, forKey: SegmentGate.enabledKey)
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        session = try await BrowserSession.restored(store: store)
    }

    override func tearDown() async throws {
        for manager in managers { await manager.flush(timeout: .seconds(1)) }
        managers = []
        webViews = []
        session?.tearDown()
        session = nil
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.removeObject(forKey: SegmentGate.enabledKey)
        UserDefaults.standard.removeObject(forKey: SegmentGate.speedLimitKey)
        try? FileManager.default.removeItem(at: directory)
    }

    func testThreeSlicesReassembleByteIdentical() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let manager = makeManager()

        let item = try await start(server.url, with: manager)
        try await until { item.destination != nil }
        XCTAssertEqual(manager.running, 1, "a segmented download holds one slot of the queue")
        try await until(seconds: 20) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        let ranged = server.requests.filter { $0["range"] != nil }
        XCTAssertEqual(ranged.count, SegmentGate.requests, "not fetched in slices")
        XCTAssertTrue(ranged.allSatisfy { $0["if-range"] == "\"v1\"" }, "a slice could be spliced from another version")
        try assertWhole(item, size: server.size)
        XCTAssertEqual(leftovers(), [], "slice files left beside the download")
    }

    func testA200ToARangeFallsBackToWebKit() async throws {
        let server = try DownloadTestServer(size: 8 * 1024 * 1024)
        defer { server.stop() }
        server.ignoresRange = true
        try await server.ready()
        let manager = makeManager()

        let item = try await start(server.url, with: manager)
        try await until(seconds: 20) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        XCTAssertTrue(server.requests.contains { $0["range"] != nil }, "never tried the slices")
        XCTAssertNil(server.requests.last?["range"], "the last request was not WebKit starting again")
        try assertWhole(item, size: server.size)
        XCTAssertEqual(leftovers(), [])
    }

    func testCookiesComeFromTheItemsSpace() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let session = try XCTUnwrap(session)
        let home = session.activeSpaceID
        let work = try await session.createSpace(name: "Work").id
        try await setCookie("home", in: session.dataStore(forSpace: home))
        try await setCookie("work", in: session.dataStore(forSpace: work))
        let manager = makeManager()

        let item = try await start(server.url, inSpace: work, with: manager)
        try await until(seconds: 20) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        let ranged = server.requests.filter { $0["range"] != nil }
        XCTAssertFalse(ranged.isEmpty)
        for request in ranged {
            XCTAssertTrue(request["cookie"]?.contains("space=work") ?? false, "the slice went without its Space's cookie")
            XCTAssertFalse(request["cookie"]?.contains("space=home") ?? false, "another Space's cookie went with the slice")
        }
    }

    /// No resume data survives a crash, only the bytes on disk. They are
    /// continued with one `Range` request rather than thrown away, with the
    /// setting off: this is resuming, not speeding up.
    func testCrashedDownloadAppendsFromTheBytesOnDisk() async throws {
        UserDefaults.standard.set(false, forKey: SegmentGate.enabledKey)
        let server = try DownloadTestServer(size: 8 * 1024 * 1024)
        defer { server.stop() }
        try await server.ready()
        let session = try XCTUnwrap(session)
        let destination = directory.appending(path: "big.bin")
        let partial = DownloadDestination.partial(for: destination)
        let onDisk = 3 * 1024 * 1024 + 17
        try Data((0 ..< onDisk).map(DownloadTestServer.byte(at:))).write(to: partial)
        let record = DownloadRecord(
            id: UUID(),
            spaceID: session.activeSpaceID,
            url: server.url,
            destinationPath: destination.path(percentEncoded: false),
            partialPath: partial.path(percentEncoded: false),
            state: .inProgress,
            bytesReceived: Int64(onDisk),
            totalBytes: Int64(server.size),
            etag: "\"v1\"",
            startedAt: Date()
        )
        let manager = makeManager()
        let item = DownloadItem(record: record, session: session)
        manager.add(item)
        XCTAssertEqual(item.state, .failed(.crash))

        manager.retry(item)
        try await until(seconds: 20) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        XCTAssertEqual(server.requests.count, 1, "started again instead of continuing")
        XCTAssertEqual(server.requests.first?["range"], "bytes=\(onDisk)-\(server.size - 1)")
        XCTAssertEqual(server.requests.first?["if-range"], "\"v1\"")
        try assertWhole(item, size: server.size)
    }

    func testPauseThenResumeContinuesEverySlice() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        server.pacesRanges = true
        try await server.ready()
        let manager = makeManager()
        let item = try await start(server.url, with: manager)
        try await until { (item.progress?.completedUnitCount ?? 0) > 3_000_000 }

        manager.pause(item)
        try await until { item.state == .paused }
        XCTAssertEqual(item.state, .paused)
        XCTAssertEqual(manager.running, 0)
        let before = server.requests.count

        manager.retry(item)
        try await until(seconds: 20) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        let resumed = server.requests.dropFirst(before).compactMap { $0["range"] }
        let starts = SegmentGate.slices(length: Int64(server.size)).map { "bytes=\($0.lowerBound)-" }
        XCTAssertFalse(resumed.isEmpty)
        for range in resumed {
            XCTAssertFalse(starts.contains { range.hasPrefix($0) }, "\(range) fetched a slice from its start again")
        }
        try assertWhole(item, size: server.size)
    }

    /// Read off the shared bucket rather than the wall clock: on a busy
    /// machine a download only gets slower, and a fast one finishes over the
    /// limit by what it still owes when its last chunk lands, which no wait is
    /// left to pay back (measured 8 to 25 % over across ten runs). So:
    /// every byte went through the bucket, the slices obeyed its waits (what
    /// is owed at the end is the buffered chunks, under half the file), and the
    /// time taken is at least what the bucket allows. Throughput against the
    /// limit is `TokenBucketTests`, on a simulated clock.
    func testSpeedLimitHoldsOnTheSlices() async throws {
        let limit = 4 * 1024 * 1024
        UserDefaults.standard.set(limit, forKey: SegmentGate.speedLimitKey)
        let server = try DownloadTestServer(size: 16 * 1024 * 1024)
        defer { server.stop() }
        try await server.ready()
        let manager = makeManager()
        let before = SliceSink.limiterState
        let takenBefore = before.bytesPerSecond == Double(limit) ? before.taken : 0
        let started = ProcessInfo.processInfo.systemUptime

        let item = try await start(server.url, with: manager)
        try await until(seconds: 30) { item.state != .inProgress }
        let elapsed = ProcessInfo.processInfo.systemUptime - started

        XCTAssertEqual(item.state, .finished)
        let bucket = SliceSink.limiterState
        let size = Double(server.size)
        XCTAssertEqual(bucket.bytesPerSecond, Double(limit))
        XCTAssertEqual(bucket.taken - takenBefore, size, "a slice received bytes the bucket never saw")
        XCTAssertLessThan(bucket.debt, size / 2, "owed \(bucket.debt) bytes at the end: the slices ran past the waits")
        XCTAssertGreaterThanOrEqual(elapsed, (size - bucket.burst - bucket.debt) / Double(limit), "faster than the limit")
    }

    // MARK: - Helpers

    private func makeManager() -> DownloadManager {
        let manager = DownloadManager()
        managers.append(manager)
        return manager
    }

    private func start(_ url: URL, inSpace spaceID: UUID? = nil, with manager: DownloadManager) async throws -> DownloadItem {
        let session = try XCTUnwrap(session)
        let spaceID = spaceID ?? session.activeSpaceID
        let webView = WebViewFactory.makeWebView(dataStore: session.dataStore(forSpace: spaceID))
        webViews.append(webView)
        let download = await webView.startDownload(using: URLRequest(url: url))
        return manager.begin(download, inSpace: spaceID, session: session)
    }

    private func setCookie(_ value: String, in store: WKWebsiteDataStore) async throws {
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: "127.0.0.1", .path: "/", .name: "space", .value: value
        ]))
        await store.httpCookieStore.setCookie(cookie)
    }

    private func assertWhole(_ item: DownloadItem, size: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let bytes = try Data(contentsOf: XCTUnwrap(item.destination))
        XCTAssertEqual(bytes.count, size, file: file, line: line)
        let firstWrong = bytes.enumerated().first { $0.element != DownloadTestServer.byte(at: $0.offset) }
        XCTAssertNil(firstWrong?.offset, "wrong byte", file: file, line: line)
    }

    /// Anything in the folder besides finished files and the test's store.
    private func leftovers() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.contains("lunadownload") }.sorted()
    }

    private func until(seconds: Double = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// A redirect keeps the Space's cookies only to the same host over the
    /// same scheme: anywhere else, or down to plain http, they are dropped.
    func testARedirectKeepsCookiesOnlyToTheSameHostAndScheme() throws {
        var original = URLRequest(url: try XCTUnwrap(URL(string: "https://files.example/a.bin")))
        original.setValue("session=1", forHTTPHeaderField: "Cookie")
        let task = URLSession.shared.dataTask(with: original)
        func hop(to text: String) -> String? {
            var next = original
            next.url = URL(string: text)
            return SliceSink.redirect(next, from: task).value(forHTTPHeaderField: "Cookie")
        }

        XCTAssertEqual(hop(to: "https://files.example/b.bin"), "session=1")
        XCTAssertNil(hop(to: "https://cdn.example/b.bin"))
        XCTAssertNil(hop(to: "http://files.example/b.bin"), "a Secure cookie went out over plain http")
    }
}
