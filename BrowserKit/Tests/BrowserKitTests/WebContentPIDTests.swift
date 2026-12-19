import BrowserKit
import Foundation
import XCTest

/// `TabController.webContentPID`, read through WebKit's private
/// `_webProcessIdentifier`. The web view is never put in a window: a page
/// loads into a WebContent process without one.
@MainActor
final class WebContentPIDTests: XCTestCase {

    func testAHibernatedTabHasNoProcess() {
        let controller = TabController(id: UUID(), dataStore: .nonPersistent())
        XCTAssertNil(controller.webContentPID)
    }

    func testALoadedTabReportsItsWebContentProcess() async throws {
        let controller = TabController(id: UUID(), dataStore: .nonPersistent())
        controller.activate()
        let view = try XCTUnwrap(controller.webView)
        view.loadHTMLString("<p>pid</p>", baseURL: URL(string: "https://example.invalid/"))

        var pid: pid_t?
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(100))
            if let found = controller.webContentPID, found > 0 { pid = found; break }
        }
        let found = try XCTUnwrap(pid, "the loaded tab reported no WebContent pid")
        XCTAssertNotEqual(found, getpid())
        XCTAssertNotNil(ProcessFootprint.of(pid: found), "the WebContent process could not be read")
        controller.hibernate()
    }
}
