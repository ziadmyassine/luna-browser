//
//  DownloadPersistenceTests.swift
//  LunaTests
//
//  A download that outlives Luna: quitting parks it with WebKit's resume
//  data, the next launch resumes it from the bytes already on disk, and the
//  request goes out with the cookies of the Space it came from.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class DownloadPersistenceTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    private var sessions: [BrowserSession] = []
    /// The pages downloads start from; a download is not kept alive by its web view.
    private var webViews: [WKWebView] = []

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
    }

    override func tearDown() async throws {
        for session in sessions { session.tearDown() }
        sessions = []
        webViews = []
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        try? FileManager.default.removeItem(at: directory)
    }

    func testPrivateItemsAreNeverWritten() async throws {
        let (store, _) = try await makeSession()
        let secret = try await BrowserSession.restored(store: store, isPrivate: true)
        sessions.append(secret)
        let item = DownloadItem(
            request: URLRequest(url: URL(string: "https://example.com/file.zip")!),
            pageURL: nil,
            filename: "file.zip",
            spaceID: secret.spaces[0].id,
            session: secret
        )
        item.willWrite(to: directory.appending(path: "file.zip"), progress: nil)
        let persistence = DownloadPersistence(store: store)

        XCTAssertNil(DownloadPersistence.record(for: item))
        persistence.save(item)
        await persistence.drain()
        let stored = try await store.downloads()
        XCTAssertTrue(stored.isEmpty, "a private window's download reached the database")
    }

    /// Nothing comes back for a private window's download, so the bytes it
    /// had written go with the window, and with the quit.
    func testAPrivateDownloadsPartialGoesWithItsWindowAndWithTheQuit() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let (store, _) = try await makeSession()
        for ending in ["window", "quit"] {
            let secret = try await BrowserSession.restored(store: store, isPrivate: true)
            sessions.append(secret)
            let manager = DownloadManager()
            let item = try await start(server.url, in: secret, with: manager)
            try await until { (item.progress?.completedUnitCount ?? 0) > 1_000_000 }
            let partial = try XCTUnwrap(item.partialURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))

            if ending == "window" { manager.forget(secret) } else { await manager.flush() }
            try await until { !FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)) }

            XCTAssertFalse(
                FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)),
                "a private download's bytes outlived the \(ending)"
            )
            let destination = try XCTUnwrap(item.destination)
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)),
                "the \(ending) did not stop the download"
            )
        }
    }

    func testQuitCancelsLiveDownloadsKeepingResumeData() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let (store, session) = try await makeSession()
        let manager = DownloadManager()
        manager.persistence = DownloadPersistence(store: store)
        let item = try await start(server.url, in: session, with: manager)

        try await until { (item.progress?.completedUnitCount ?? 0) > 2_000_000 }
        let started = Date()
        await manager.flush()

        XCTAssertLessThan(Date().timeIntervalSince(started), 2.5, "quit waited past its time box")
        XCTAssertEqual(item.state, .paused)
        let stored = try await store.downloads()
        let record = try XCTUnwrap(stored.first)
        XCTAssertEqual(record.state, .paused)
        XCTAssertNotNil(record.resumeData, "the quit threw the resume data away")
        XCTAssertEqual(record.etag, "\"v1\"")
        let partial = URL(filePath: record.partialPath)
        XCTAssertTrue(partial.lastPathComponent.hasSuffix(".lunadownload"))
        XCTAssertGreaterThan(try fileSize(partial), 0, "no partial file on disk to resume from")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: record.destinationPath),
            "a truncated file sits under the real name"
        )
    }

    func testResumeAfterRelaunchSendsRangeFromBytesOnDisk() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        let (store, session) = try await makeSession()
        let first = DownloadManager()
        first.persistence = DownloadPersistence(store: store)
        let original = try await start(server.url, in: session, with: first)
        try await until { (original.progress?.completedUnitCount ?? 0) > 2_000_000 }
        await first.flush()
        let partial = try XCTUnwrap(original.partialURL)
        let onDisk = try fileSize(partial)

        // The next launch: a new manager, reading what the last one left.
        let relaunched = DownloadManager()
        relaunched.persistence = DownloadPersistence(store: store)
        let restored = await relaunched.restore(into: session)
        let item = try XCTUnwrap(restored.first)
        XCTAssertEqual(item.state, .paused)

        relaunched.retry(item)
        try await until(seconds: 20) { item.state != .inProgress }
        await relaunched.persistence?.drain()

        XCTAssertEqual(item.state, .finished)
        let resumed = try XCTUnwrap(server.requests.last)
        XCTAssertEqual(resumed["range"], "bytes=\(onDisk)-", "WebKit did not resume from the bytes on disk")
        let destination = try XCTUnwrap(item.destination)
        XCTAssertEqual(destination.lastPathComponent, "big.bin")
        let bytes = try Data(contentsOf: destination)
        XCTAssertEqual(bytes.count, server.size)
        XCTAssertTrue(bytes.enumerated().allSatisfy { $0.element == DownloadTestServer.byte(at: $0.offset) })
        XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))
        let left = try await store.downloads()
        XCTAssertTrue(left.isEmpty, "a finished download stayed in the database")
    }

    /// Spaces keep separate cookie jars, so a retry through the active Space's
    /// tab sends the wrong account's cookies.
    func testRetryUsesTheItemsSpaceStore() async throws {
        let (_, session) = try await makeSession()
        let home = session.activeSpaceID
        let work = try await session.createSpace(name: "Work")
        session.switchSpace(home)
        let tab = session.newTab(url: nil)
        session.activateTab(tab)
        let item = DownloadItem(
            request: URLRequest(url: URL(string: "https://example.com/file.zip")!),
            pageURL: nil,
            filename: "file.zip",
            spaceID: work.id,
            session: session
        )

        let webView = try XCTUnwrap(DownloadManager().resumingWebView(for: item))

        XCTAssertTrue(webView.configuration.websiteDataStore === session.dataStore(forSpace: work.id))
        XCTAssertFalse(webView.configuration.websiteDataStore === session.dataStore(forSpace: home))
    }

    // MARK: - Helpers

    private func makeSession() async throws -> (BrowserStore, BrowserSession) {
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        let session = try await BrowserSession.restored(store: store)
        sessions.append(session)
        return (store, session)
    }

    private func start(_ url: URL, in session: BrowserSession, with manager: DownloadManager) async throws -> DownloadItem {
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
