//
//  DownloadInterruptReasonTests.swift
//  LunaTests
//
//  Why a download stopped, read off whatever error WebKit, Foundation or the
//  filesystem handed back, so the row can say it in one line.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class DownloadInterruptReasonTests: XCTestCase {

    func testErrorTable() {
        let table: [(NSError, DownloadInterruptReason)] = [
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), .network),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet), .network),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut), .network),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost), .network),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled), .user),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile), .file),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotCreateFile), .file),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse), .server(nil)),
            (NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError), .user),
            (NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError), .file),
            (NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError), .file),
            (NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)), .file),
            (NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)), .file),
            (NSError(domain: NSPOSIXErrorDomain, code: Int(ECONNRESET)), .network)
        ]
        for (error, expected) in table {
            XCTAssertEqual(DownloadInterruptReason(error: error), expected, "\(error.domain) \(error.code)")
        }
    }

    /// The disk filling up arrives wrapped in whatever the network layer
    /// was doing at the time.
    func testTheUnderlyingErrorDecides() {
        let disk = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let wrapped = NSError(domain: "WebKitErrorDomain", code: 1, userInfo: [NSUnderlyingErrorKey: disk])
        XCTAssertEqual(DownloadInterruptReason(error: wrapped), .file)
    }

    func testHTTP403IsServer() {
        XCTAssertEqual(DownloadInterruptReason(status: 403), .server(403))
        XCTAssertEqual(DownloadInterruptReason(status: 404), .server(404))
        XCTAssertNil(DownloadInterruptReason(status: 200))
        XCTAssertNil(DownloadInterruptReason(status: 206))
    }

    /// What goes into the database comes back as the same reason.
    func testRoundTripsThroughItsStoredForm() {
        let all: [DownloadInterruptReason] = [.file, .network, .server(403), .server(nil), .user, .crash]
        for reason in all {
            XCTAssertEqual(DownloadInterruptReason(rawValue: reason.rawValue), reason)
        }
        // A row written before reasons were kept said only that it stopped.
        XCTAssertEqual(DownloadInterruptReason(stored: "Stopped when Luna closed"), .crash)
        XCTAssertEqual(DownloadInterruptReason(stored: nil), .crash)
    }

    func testEveryReasonHasALine() {
        let all: [DownloadInterruptReason] = [.file, .network, .server(403), .server(nil), .user, .crash]
        let lines = all.map(\.line)
        XCTAssertFalse(lines.contains(where: \.isEmpty))
        XCTAssertEqual(Set(lines).count, lines.count, "two reasons read the same")
        XCTAssertTrue(DownloadInterruptReason.server(403).line.contains("403"))
    }

    /// A link that has expired answers 403 with a page of HTML. That page is
    /// not the file, so it is not saved as one.
    func testA403FailsTheDownloadAsServer() async throws {
        let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        defer {
            UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
            try? FileManager.default.removeItem(at: directory)
        }
        let server = try DownloadTestServer(size: 64 * 1024)
        server.status = 403
        defer { server.stop() }
        try await server.ready()
        let webView = WebViewFactory.makeWebView(dataStore: .nonPersistent())
        let manager = DownloadManager()

        let download = await webView.startDownload(using: URLRequest(url: server.url))
        let item = manager.begin(download)
        let deadline = Date().addingTimeInterval(10)
        while item.state == .inProgress, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }

        XCTAssertEqual(item.state, .failed(.server(403)))
        XCTAssertTrue(manager.items.contains { $0 === item }, "the row went instead of saying why")
        let left = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        XCTAssertEqual(left, [], "the error page was saved as the file")
        withExtendedLifetime(webView) {}
    }
}
