//
//  LinkHarvestTests.swift
//  LunaTests
//
//  "Download all links of type X": which of a page's links count as files,
//  grouped by extension; the script that reads them out of a page; and the
//  start path, which hands every chosen link to the queue through WebKit with
//  the page as Referer. The start path runs real downloads against
//  `DownloadTestServer`.
//

import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class LinkHarvestTests: XCTestCase {

    private let page = URL(string: "https://example.com/files/index.html")!

    // MARK: - Grouping

    func testFiltersByExtensionAndDeduplicates() {
        let hrefs = [
            "https://example.com/files/a.pdf",
            "https://example.com/files/a.pdf#page=2",
            "https://example.com/files/b.PDF",
            "https://cdn.example.com/c.zip?token=1",
            "https://example.com/files/a.pdf",
            "https://example.com/files/index.html#top",
            "https://example.com/files/other.html",
            "https://example.com/about",
            "javascript:void(0)",
            "mailto:someone@example.com",
            "ftp://example.com/d.zip",
            "https://example.com/files/weird.not-an-ext",
            "https://example.com/files/"
        ]

        let groups = LinkHarvest.groups(from: hrefs, page: page)

        XCTAssertEqual(groups.map(\.fileExtension), ["pdf", "zip"])
        XCTAssertEqual(groups.first?.urls.map(\.absoluteString), [
            "https://example.com/files/a.pdf",
            "https://example.com/files/b.PDF"
        ])
        XCTAssertEqual(groups.last?.urls.map(\.absoluteString), ["https://cdn.example.com/c.zip?token=1"])
    }

    func testShowsTheMostCommonTypesFirstAndCapsThem() {
        var hrefs: [String] = []
        for (index, ext) in ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"].enumerated() {
            for copy in 0 ... index { hrefs.append("https://example.com/\(copy).\(ext)") }
        }

        let groups = LinkHarvest.groups(from: hrefs, page: page)

        XCTAssertEqual(groups.count, LinkHarvest.maxTypes)
        XCTAssertEqual(groups.first?.fileExtension, "j")
        XCTAssertEqual(groups.first?.urls.count, 10)
    }

    // MARK: - The page script

    func testHarvestReadsResolvedLinksFromThePage() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        webView.loadHTMLString("""
        <a href="report.pdf">Report</a>
        <a href="/data/sheet.csv">Sheet</a>
        <a href="#top">Top</a>
        """, baseURL: page)
        let deadline = Date().addingTimeInterval(5)
        while webView.isLoading || webView.url == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }

        let hrefs = await LinkHarvest.harvest(in: webView)

        XCTAssertEqual(hrefs, [
            "https://example.com/files/report.pdf",
            "https://example.com/data/sheet.csv",
            "https://example.com/files/index.html#top"
        ])
    }

    // MARK: - The picker

    private var sample: [LinkHarvest.Group] {
        LinkHarvest.groups(from: [
            "https://example.com/1.pdf", "https://example.com/2.pdf", "https://example.com/3.pdf",
            "https://example.com/a.zip", "https://example.com/b.zip",
            "https://example.com/" + String(repeating: "long-name-", count: 12) + ".epub"
        ], page: page)
    }

    func testThePickerStartsTheTypesSwitchedOnAndSaysHowMany() throws {
        var started: [URL] = []
        let picker = LinkPicker(groups: sample)
        let content = picker.content { started = $0 }

        XCTAssertEqual(content.toggles.map(\.title), ["PDF (3)", "ZIP (2)", "EPUB (1)"])
        XCTAssertEqual(content.toggles.map(\.isOn), [true, false, false], "only the commonest type starts on")
        XCTAssertEqual(picker.startTitle, "Download 3 Files")
        content.toggles[1].set(true)
        XCTAssertEqual(picker.startTitle, "Download 5 Files")
        content.toggles[0].set(false)
        content.toggles[1].set(false)
        XCTAssertEqual(picker.startTitle, "No File Types On")
        content.toggles[2].set(true)
        XCTAssertEqual(picker.startTitle, "Download 1 File")

        try XCTUnwrap(content.actions.first?.first).run()
        XCTAssertEqual(started.map(\.pathExtension), ["epub"])
    }

    /// Measured: the type rows and the start row share one column for the
    /// glyph and one for the title, the switches line up, and nothing runs
    /// past the panel or under a switch.
    func testThePickerRowsShareTheirColumns() throws {
        let picker = LinkPicker(groups: sample)
        let panel = SiteSettingsPanel(
            frame: NSRect(x: 0, y: 0, width: 1200, height: 900), edge: .below, content: picker.content { _ in }
        )
        panel.layoutSubtreeIfNeeded()

        XCTAssertEqual(panel.body.frame.width, SiteSettingsMetrics.width)
        XCTAssertEqual(panel.body.frame.height, picker.content { _ in }.height)
        XCTAssertEqual(panel.rows.count, sample.count + 1)
        var switchColumns: Set<CGFloat> = []
        for row in panel.rows {
            XCTAssertEqual(row.frame.height, SiteSettingsMetrics.rowHeight)
            let glyph = try XCTUnwrap(row.subviews.first { $0 is NSImageView })
            let title = try XCTUnwrap(row.subviews.first { $0 is NSTextField })
            XCTAssertEqual(glyph.frame.minX, SiteSettingsMetrics.glyphX, accuracy: 0.01)
            XCTAssertEqual(title.frame.minX, SiteSettingsMetrics.titleX.rounded(.down), accuracy: 1)
            XCTAssertLessThanOrEqual(title.frame.maxX, row.bounds.width)
            if let toggle = row.toggle {
                XCTAssertLessThanOrEqual(title.frame.maxX, toggle.frame.minX)
                switchColumns.insert(toggle.frame.minX)
            }
        }
        XCTAssertEqual(switchColumns.count, 1, "the switches do not line up")
    }

    func testThePickersSymbolsExist() {
        for name in LinkPicker.Glyph.all {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
        }
    }

    // MARK: - Starting them

    func testStartingLinksQueuesEachOneWithinTheCap() async throws {
        let (server, manager, session) = try await downloads()
        defer { server.stop() }
        let urls = (0 ..< 5).map { server.url.deletingLastPathComponent().appending(path: "file\($0).bin") }

        let items = manager.enqueue(urls, from: server.url, inSpace: session.activeSpaceID, session: session)
        try await until { items.count(where: { $0.destination != nil }) == DownloadQueue.defaultCap }
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(items.count, urls.count)
        XCTAssertEqual(items.compactMap(\.request?.url), urls)
        XCTAssertEqual(manager.running, DownloadQueue.defaultCap, "more ran at once than the cap")
        XCTAssertEqual(items.count(where: { $0.state == .queued }), urls.count - DownloadQueue.defaultCap)
        XCTAssertEqual(server.requests.count, DownloadQueue.defaultCap, "a waiting link was requested early")
    }

    func testStartedLinksSendThePagesOriginAsReferer() async throws {
        let (server, manager, session) = try await downloads()
        defer { server.stop() }
        let referer = server.url.deletingLastPathComponent().appending(path: "list.html")
        var withFragment = try XCTUnwrap(URLComponents(url: referer, resolvingAgainstBaseURL: false))
        withFragment.fragment = "files"

        let items = manager.enqueue([server.url], from: try XCTUnwrap(withFragment.url), inSpace: session.activeSpaceID, session: session)
        try await until { items.first?.destination != nil }

        // WebKit trims it to the origin, as `strict-origin-when-cross-origin`
        // does for a request no document made (measured, macOS 26.5). Still
        // the site's own, which is what a host checking Referer looks at.
        let origin = try XCTUnwrap(URL(string: "/", relativeTo: referer)?.absoluteURL.absoluteString)
        XCTAssertEqual(server.requests.first?["referer"], origin)
    }

    /// The Referer a link keeps is what the browser's policy sends, because
    /// the segmented path and the database take it from the item as it is:
    /// the origin to another site, nothing from https to http.
    func testAStoredRefererKeepsOnlyWhatTheBrowserWouldSend() {
        let page = URL(string: "https://site.example/private/list?token=abc")!
        let links = ["https://files.example/a.zip", "http://files.example/b.zip", "https://site.example/c.zip"].compactMap(URL.init(string:))

        let items = DownloadManager().enqueue(links, from: page, inSpace: nil, session: nil)

        XCTAssertEqual(
            items.map { $0.request?.value(forHTTPHeaderField: "Referer") },
            ["https://site.example/", nil, "https://site.example/private/list?token=abc"]
        )
    }

    // MARK: - Helpers

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    private var managers: [DownloadManager] = []
    private var session: BrowserSession?

    override func tearDown() async throws {
        for manager in managers { await manager.flush(timeout: .seconds(1)) }
        managers = []
        session?.tearDown()
        session = nil
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        try? FileManager.default.removeItem(at: directory)
    }

    private func downloads() async throws -> (DownloadTestServer, DownloadManager, BrowserSession) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        let session = try await BrowserSession.restored(store: store)
        self.session = session
        let server = try DownloadTestServer()
        try await server.ready()
        let manager = DownloadManager()
        managers.append(manager)
        return (server, manager, session)
    }

    private func until(seconds: Double = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }
}
