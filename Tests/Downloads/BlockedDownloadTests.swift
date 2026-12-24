//
//  BlockedDownloadTests.swift
//  LunaTests
//
//  §15.4's "Download blocked", from a real page: a frame of another site makes
//  a file itself and clicks its link with no gesture. Download on the toast
//  saves that file, and the toast going away unanswered saves nothing.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class BlockedDownloadTests: XCTestCase {

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    private var server: DownloadTestServer!
    private var host: Host!
    private var controller: TabController!

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        server = try DownloadTestServer()
        try await server.ready()
        host = Host()
        controller = TabController(id: UUID(), dataStore: .nonPersistent())
        controller.delegate = host
        controller.activate()
    }

    override func tearDown() async throws {
        controller.hibernate()
        controller = nil
        host = nil
        server.stop()
        server = nil
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        try? FileManager.default.removeItem(at: directory)
    }

    func testAllowingSavesTheFileThePageHasLetGoOf() async throws {
        let blocked = try await blockedDownload()
        // Long enough for WebKit to have asked where to put it.
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(try saved(), [], "a blocked download reached the disk before the answer")

        let item = try allow(blocked)
        try await until { item.state == .finished }
        XCTAssertEqual(item.state, .finished)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(item.destination), encoding: .utf8), "only here")
        XCTAssertEqual(try saved(), ["key.json"])
    }

    func testAllowingAtOnceSavesItToo() async throws {
        let blocked = try await blockedDownload()
        let item = try allow(blocked)
        try await until { item.state == .finished }
        XCTAssertEqual(item.state, .finished)
        XCTAssertEqual(try saved(), ["key.json"])
    }

    /// Why the download is held: its address is dead once the page revokes it.
    func testTheAddressAskedForAgainFails() async throws {
        let blocked = try await blockedDownload()
        let request = try XCTUnwrap(host.request)
        blocked.refuse()
        let again = await controller.webView?.startDownload(using: request)
        let item = try host.manager.begin(XCTUnwrap(again))
        try await until { item.state != .inProgress }
        XCTAssertNotEqual(item.state, .finished)
    }

    func testRefusingSavesNothing() async throws {
        let blocked = try await blockedDownload()
        try await Task.sleep(for: .seconds(1))
        blocked.refuse()
        blocked.allow { _ in XCTFail("a refused download was started") }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(try saved(), [])
    }

    func testAToastWithNowhereToShowIsUnanswered() {
        var unanswered = false
        var toast = PageToast.downloadBlocked("example.com") {}
        toast.onUnanswered = { unanswered = true }
        toast.show(in: NSWindow())
        XCTAssertTrue(unanswered)
    }

    // MARK: - Helpers

    /// `127.0.0.1` in a page of `localhost`: another site to §15.4. The frame
    /// revokes the link and goes away, as pages that make files do.
    private func blockedDownload() async throws -> BlockedDownload {
        server.files["/frame.html"] = Data("""
        <body><script>
        setTimeout(function () {
          var link = document.createElement('a');
          link.href = URL.createObjectURL(new Blob(['only here'], { type: 'application/json' }));
          link.download = 'key.json';
          document.body.appendChild(link);
          link.click();
          setTimeout(function () { URL.revokeObjectURL(link.href); }, 0);
        }, 300);
        </script></body>
        """.utf8)
        controller.webView?.loadHTMLString(
            "<iframe src=\"http://127.0.0.1:\(server.port)/frame.html\"></iframe>",
            baseURL: URL(string: "http://localhost/page")
        )
        try await until { self.host.blocked != nil }
        XCTAssertFalse(host.startedUnasked, "the download was not blocked")
        return try XCTUnwrap(host.blocked)
    }

    private func allow(_ blocked: BlockedDownload) throws -> DownloadItem {
        var item: DownloadItem?
        blocked.allow { item = host.manager.begin($0) }
        return try XCTUnwrap(item)
    }

    private func saved() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
    }

    private func until(seconds: Double = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
    }

    private final class Host: TabControllerDelegate {
        let manager = DownloadManager()
        var blocked: BlockedDownload?
        var request: URLRequest?
        var startedUnasked = false
        func tabController(_ controller: TabController, didChange state: TabState) {}
        func tabController(_ controller: TabController, wantsNewTabFor url: URL?, configuration: WKWebViewConfiguration)
            -> WKWebView? { nil }
        func tabController(_ controller: TabController, didStartDownload download: WKDownload) {
            startedUnasked = true
            download.cancel()
        }
        func tabController(_ controller: TabController, didBlockDownload download: WKDownload, from host: String?) {
            request = download.originalRequest
            blocked = BlockedDownload(download)
        }
        func tabController(_ controller: TabController, didFailWith error: Error) {}
    }
}
