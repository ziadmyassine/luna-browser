//
//  FileProgressPublisherTests.swift
//  LunaTests
//
//  The progress Finder draws on a downloading file and the Dock draws on the
//  Downloads stack. Finder and the Dock find it through
//  `Progress.addSubscriber(forFileURL:)`, so the tests subscribe the same way.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class FileProgressPublisherTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    private var subscribers: [Any] = []
    /// The pages downloads start from; a download is not kept alive by its web view.
    private var webViews: [WKWebView] = []

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
    }

    override func tearDown() async throws {
        subscribers.forEach(Progress.removeSubscriber)
        subscribers = []
        webViews = []
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        try? FileManager.default.removeItem(at: directory)
    }

    func testPublishedProgressIsVisibleToASubscriber() async throws {
        let source = Progress(totalUnitCount: 1000)
        let partial = directory.appending(path: "report.pdf.lunadownload")
        let watcher = watch()

        let publisher = FileProgressPublisher(mirroring: source, fileURL: partial, icon: nil) {}
        defer { publisher.unpublish() }
        try await until { watcher.seen != nil }

        let seen = try XCTUnwrap(watcher.seen)
        // A subscriber holds a proxy, which carries these in `userInfo` and
        // answers nil from the `fileURL` and `fileOperationKind` properties.
        let fileURL = seen.userInfo[.fileURLKey] as? URL
        XCTAssertEqual(fileURL?.standardizedFileURL, partial.standardizedFileURL)
        XCTAssertEqual(seen.kind, .file)
        XCTAssertEqual(seen.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind, .downloading)
        XCTAssertEqual(seen.totalUnitCount, 1000)

        source.completedUnitCount = 400
        try await until { seen.completedUnitCount == 400 }
        XCTAssertEqual(seen.completedUnitCount, 400, "the subscriber does not follow the download")
    }

    func testCancellingTheSubscribersProxyCancelsTheDownload() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let watcher = watch()
        let manager = DownloadManager()
        let item = try await start(server.url, with: manager)
        try await until { watcher.seen != nil && (item.progress?.completedUnitCount ?? 0) > 500_000 }

        // What Finder's cancel button and the Dock's do.
        try XCTUnwrap(watcher.seen).cancel()
        try await until { item.state != .inProgress }
        XCTAssertEqual(item.state, .cancelled)
        try await until { watcher.unpublished } // a cancelled download stayed in Finder
    }

    func testFinishedOrFailedUnpublishes() async throws {
        let server = try DownloadTestServer(size: 1024 * 1024)
        defer { server.stop() }
        try await server.ready()
        let manager = DownloadManager()

        let finishing = watch()
        let finished = try await start(server.url, with: manager)
        try await until { finished.state != .inProgress }
        XCTAssertEqual(finished.state, .finished)
        try await until { finishing.seen != nil } // the download was never published
        try await until { finishing.unpublished } // a finished download stayed in Finder
        removeSubscribers()

        let dropping = try DownloadTestServer()
        dropping.dropAfter = 2 * 1024 * 1024
        defer { dropping.stop() }
        try await dropping.ready()
        let failing = watch()
        let failed = try await start(dropping.url, with: manager)
        try await until { failed.state != .inProgress }
        guard case .failed = failed.state else { return XCTFail("expected a failure, got \(failed.state)") }
        try await until { failing.seen != nil } // the download was never published
        try await until { failing.unpublished } // a failed download stayed in Finder
    }

    // MARK: - Helpers

    /// What one subscriber has heard, the way Finder would hear it.
    @MainActor
    private final class Watcher {
        var seen: Progress?
        var unpublished = false
    }

    /// Foundation tells a subscriber about a publish and an unpublish
    /// asynchronously, about 20 ms after the call returns even in this
    /// process, so a test waits for what it hears rather than reading it the
    /// moment the download's state changes. Read at once, a loaded machine
    /// failed with a download that had already been unpublished.
    private func watch() -> Watcher {
        let watcher = Watcher()
        let subscriber = Progress.addSubscriber(forFileURL: directory) { progress in
            MainActor.assumeIsolated { watcher.seen = progress }
            return {
                MainActor.assumeIsolated { watcher.unpublished = true }
            }
        }
        subscribers.append(subscriber)
        return watcher
    }

    private func removeSubscribers() {
        subscribers.forEach(Progress.removeSubscriber)
        subscribers = []
    }

    private func start(_ url: URL, with manager: DownloadManager) async throws -> DownloadItem {
        let webView = WebViewFactory.makeWebView(dataStore: .nonPersistent())
        webViews.append(webView)
        let download = await webView.startDownload(using: URLRequest(url: url))
        return manager.begin(download)
    }
}
