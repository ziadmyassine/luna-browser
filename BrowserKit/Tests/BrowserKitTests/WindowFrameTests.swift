import AppKit
import BrowserKit
import WebKit
import XCTest

/// `window.outerWidth` and `outerHeight` are the window's size, as in Safari.
/// A web view with no answer for WebKit's window-frame question reports 0 × 0,
/// which is a headless browser's signature: Hetzner's bot check reloaded until
/// it put the session on hold.
@MainActor
final class WindowFrameTests: XCTestCase {

    func testOuterSizeIsTheWindowsFrame() async throws {
        let controller = TabController(id: UUID(), dataStore: .nonPersistent())
        let host = Host()
        controller.delegate = host
        controller.activate()
        let view = try XCTUnwrap(controller.webView)
        // Off every screen and never ordered front, so the test takes no focus.
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 900, height: 700),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        view.frame = window.contentView?.bounds ?? .zero
        window.contentView?.addSubview(view)

        view.loadHTMLString("<p>x</p>", baseURL: URL(string: "https://example.invalid/"))
        for _ in 0..<50 where view.isLoading || view.url == nil { try await Task.sleep(for: .milliseconds(100)) }

        let size = try await view.evaluateJavaScript("[outerWidth, outerHeight]") as? [Int]
        XCTAssertEqual(size, [Int(window.frame.width), Int(window.frame.height)])
    }

    private final class Host: TabControllerDelegate {
        func tabController(_ controller: TabController, didChange state: TabState) {}
        func tabController(_ controller: TabController, wantsNewTabFor url: URL?, configuration: WKWebViewConfiguration)
            -> WKWebView? { nil }
        func tabController(_ controller: TabController, didStartDownload download: WKDownload) { download.cancel() }
        func tabController(_ controller: TabController, didFailWith error: Error) {}
    }
}
