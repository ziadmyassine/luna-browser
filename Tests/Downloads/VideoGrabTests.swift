//
//  VideoGrabTests.swift
//  LunaTests
//
//  Download Video end to end against `DownloadTestServer` serving a small
//  clear HLS stream from `Fixtures/hls`: the page script that finds the
//  playlist, the survey that turns it into qualities (and refuses an
//  encrypted or live one), the grab that fetches every segment with the
//  Space's cookie and joins them into one .mp4, and the picker.
//
//  The fixture is 4 s of ffmpeg's test pattern and a 440 Hz tone: two video
//  variants (320x180 as byte ranges of one file, 160x90 as separate fMP4
//  segments) sharing one audio rendition, and a muxed MPEG-TS stream.
//

import AVFoundation
import BrowserKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class VideoGrabTests: XCTestCase {

    // MARK: - Finding the playlist

    func testThePageScriptFindsLoadedAndDeclaredPlaylists() async throws {
        let server = try await serve()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        webView.loadHTMLString("""
        <video><source src="hls/muxed/index.m3u8" type="application/x-mpegURL"></video>
        <script>fetch('hls/multivariant.m3u8').then(r => r.text()).then(() => { document.title = 'fetched' })</script>
        """, baseURL: server.url)
        try await until { webView.title == "fetched" }

        let found = await VideoDetect.playlists(in: webView)

        XCTAssertEqual(Set(found), [url(server, "multivariant.m3u8"), url(server, "muxed/index.m3u8")])
    }

    // MARK: - The survey

    func testTheSurveyOffersEachQualityWithItsAudio() async throws {
        let server = try await serve()
        let fetcher = try await fetcher(for: server)

        let candidates = [url(server, "multivariant.m3u8"), url(server, "ranged/index.m3u8")]
        let offers = try await VideoSurvey.offers(from: candidates, fetcher: fetcher)

        XCTAssertEqual(offers.count, 1, "a variant the multivariant already lists came back as a video of its own")
        let qualities = try XCTUnwrap(offers.first).qualities
        XCTAssertEqual(qualities.map(\.title), ["180p", "90p"])
        XCTAssertEqual(qualities.map(\.video), [url(server, "ranged/index.m3u8"), url(server, "low/index.m3u8")])
        XCTAssertEqual(qualities.map(\.audio), [url(server, "audio/index.m3u8"), url(server, "audio/index.m3u8")])
    }

    func testTheSurveyRefusesAnEncryptedStream() async throws {
        let server = try await serve()
        server.files["/hls/locked.m3u8"] = Data("""
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=1000,RESOLUTION=160x90
        locked-media.m3u8
        """.utf8)
        server.files["/hls/locked-media.m3u8"] = Data("""
        #EXTM3U
        #EXT-X-KEY:METHOD=AES-128,URI="key.bin"
        #EXTINF:1,
        muxed/seg0.ts
        #EXT-X-ENDLIST
        """.utf8)
        let fetcher = try await fetcher(for: server)

        do {
            _ = try await VideoSurvey.offers(from: [url(server, "locked.m3u8")], fetcher: fetcher)
            XCTFail("an encrypted stream was offered")
        } catch {
            XCTAssertEqual(error, .encrypted)
        }
        XCTAssertFalse(server.requests.contains { $0[":path"]?.contains("key.bin") ?? false }, "the key was fetched")
    }

    func testTheSurveyRefusesALiveStream() async throws {
        let server = try await serve()
        server.files["/hls/live.m3u8"] = Data("""
        #EXTM3U
        #EXT-X-TARGETDURATION:1
        #EXTINF:1,
        muxed/seg0.ts
        """.utf8)
        let fetcher = try await fetcher(for: server)

        do {
            _ = try await VideoSurvey.offers(from: [url(server, "live.m3u8")], fetcher: fetcher)
            XCTFail("a live stream was offered")
        } catch {
            XCTAssertEqual(error, .live)
        }
    }

    // MARK: - The grab

    func testGrabJoinsVideoAndAudioIntoOneMP4WithTheSpacesCookie() async throws {
        let server = try await serve()
        let session = try XCTUnwrap(session)
        let work = try await session.createSpace(name: "Work").id
        try await setCookie("home", in: session.dataStore(forSpace: session.activeSpaceID))
        try await setCookie("work", in: session.dataStore(forSpace: work))
        let manager = makeManager()
        let fetcher = try await fetcher(for: server, space: work)
        let offers = try await VideoSurvey.offers(from: [url(server, "multivariant.m3u8")], fetcher: fetcher)
        let quality = try XCTUnwrap(offers.first?.qualities.first)
        server.clearRequests()

        let started = Date()
        let grab = VideoGrab(quality: quality, userAgent: "LunaTest/1", page: server.url)
        let item = manager.start(grab, named: "Test Pattern", inSpace: work, session: session)
        XCTAssertEqual(manager.running, 1, "a grab holds one slot of the queue")
        try await until(seconds: 30) { item.state != .inProgress }
        let seconds = Date().timeIntervalSince(started)

        XCTAssertEqual(item.state, .finished)
        let destination = try XCTUnwrap(item.destination)
        XCTAssertEqual(destination.lastPathComponent, "Test Pattern.mp4")
        let asset = AVURLAsset(url: destination)
        let duration = try await asset.load(.duration).seconds
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(video.count, 1)
        XCTAssertEqual(audio.count, 1)
        XCTAssertEqual(duration, 4, accuracy: 0.5)
        let size = try await video.first?.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 320, height: 180), "not the quality chosen")
        let quarantine = try destination.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
        XCTAssertNotNil(quarantine, "the file went without its quarantine record")

        let segments = server.requests.filter { $0[":path"]?.hasSuffix(".m3u8") == false }
        XCTAssertEqual(segments.count, 5 + 6, "video init + 4 ranges, audio init + 5 segments")
        for request in server.requests {
            XCTAssertTrue(request["cookie"]?.contains("space=work") ?? false, "\(request[":path"] ?? "") went without its Space's cookie")
            XCTAssertFalse(request["cookie"]?.contains("space=home") ?? false, "another Space's cookie went with the segment")
            XCTAssertEqual(request["user-agent"], "LunaTest/1")
        }
        XCTAssertTrue(segments.contains { $0["range"] == "bytes=840-6016" }, "the byte range was not asked for")
        XCTAssertEqual(leftovers(), [], "work files left in the downloads folder")
        let bytes = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        print("VideoGrab e2e: \(String(format: "%.2f", seconds)) s, \(bytes) bytes, duration \(String(format: "%.3f", duration)) s")
    }

    func testGrabJoinsAMuxedTransportStream() async throws {
        let server = try await serve()
        let session = try XCTUnwrap(session)
        let manager = makeManager()
        let fetcher = try await fetcher(for: server)
        let offers = try await VideoSurvey.offers(from: [url(server, "muxed/index.m3u8")], fetcher: fetcher)
        let quality = try XCTUnwrap(offers.first?.qualities.first)
        XCTAssertNil(quality.audio)

        let grab = VideoGrab(quality: quality, userAgent: "LunaTest/1", page: server.url)

        let item = manager.start(grab, named: "Muxed", inSpace: session.activeSpaceID, session: session)
        try await until(seconds: 30) { item.state != .inProgress }

        XCTAssertEqual(item.state, .finished)
        let asset = AVURLAsset(url: try XCTUnwrap(item.destination))
        let duration = try await asset.load(.duration).seconds
        let video = try await asset.loadTracks(withMediaType: .video).count
        let audio = try await asset.loadTracks(withMediaType: .audio).count
        XCTAssertEqual(video, 1)
        XCTAssertEqual(audio, 1)
        XCTAssertEqual(duration, 3, accuracy: 0.5)
    }

    func testAGrabOverTheCapWaitsItsTurn() async throws {
        let server = try await serve()
        let session = try XCTUnwrap(session)
        let manager = makeManager()
        manager.queue.cap = 0
        let fetcher = try await fetcher(for: server)
        let offers = try await VideoSurvey.offers(from: [url(server, "muxed/index.m3u8")], fetcher: fetcher)
        let quality = try XCTUnwrap(offers.first?.qualities.first)
        server.clearRequests()

        let grab = VideoGrab(quality: quality, userAgent: "LunaTest/1", page: server.url)

        let item = manager.start(grab, named: "Waits", inSpace: session.activeSpaceID, session: session)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(item.state, .queued)
        XCTAssertTrue(server.requests.isEmpty, "a waiting grab fetched")

        manager.queue.cap = DownloadQueue.defaultCap
        manager.promote()
        try await until(seconds: 30) { item.state != .inProgress && item.state != .queued }
        XCTAssertEqual(item.state, .finished)
    }

    // MARK: - The picker

    private var sampleOffers: [VideoOffer] {
        [VideoOffer(qualities: [
            VideoQuality(video: URL(string: "https://e.com/1080.m3u8")!, audio: nil, bandwidth: 5_000_000, height: 1080),
            VideoQuality(video: URL(string: "https://e.com/360.m3u8")!, audio: nil, bandwidth: 800_000, height: 360)
        ])]
    }

    func testThePickerStartsTheQualityClicked() throws {
        var started: VideoQuality?
        let content = VideoPicker.content(for: sampleOffers) { started = $0 }

        XCTAssertEqual(content.heading, "Download Video")
        XCTAssertEqual(content.actions.flatMap { $0 }.map(\.title), ["1080p", "360p"])
        try XCTUnwrap(content.actions.first?.last).run()
        XCTAssertEqual(started?.height, 360)
    }

    /// Measured: every quality row shares the glyph and title columns and
    /// fits the panel.
    func testThePickerRowsShareTheirColumns() throws {
        let content = VideoPicker.content(for: sampleOffers) { _ in }
        let panel = SiteSettingsPanel(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), edge: .below, content: content)
        panel.layoutSubtreeIfNeeded()

        XCTAssertEqual(panel.body.frame.width, SiteSettingsMetrics.width)
        XCTAssertEqual(panel.body.frame.height, content.height)
        XCTAssertEqual(panel.rows.count, 2)
        for row in panel.rows {
            XCTAssertEqual(row.frame.height, SiteSettingsMetrics.rowHeight)
            let glyph = try XCTUnwrap(row.subviews.first { $0 is NSImageView })
            let title = try XCTUnwrap(row.subviews.first { $0 is NSTextField })
            XCTAssertEqual(glyph.frame.minX, SiteSettingsMetrics.glyphX, accuracy: 0.01)
            XCTAssertEqual(title.frame.minX, SiteSettingsMetrics.titleX.rounded(.down), accuracy: 1)
            XCTAssertLessThanOrEqual(title.frame.maxX, row.bounds.width)
        }
        print("VideoPicker geometry: body \(panel.body.frame.size), rows \(panel.rows.map(\.frame.minY))")
    }

    func testThePickersSymbolsExist() {
        for name in VideoPicker.Glyph.all {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
        }
    }

    // MARK: - Helpers

    private let directory = URL.temporaryDirectory.appending(path: "luna-tests-\(UUID().uuidString)")
    private var managers: [DownloadManager] = []
    private var servers: [DownloadTestServer] = []
    private var session: BrowserSession?

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        let store = try BrowserStore(path: directory.appending(path: "\(UUID().uuidString).sqlite"))
        session = try await BrowserSession.restored(store: store)
    }

    override func tearDown() async throws {
        for manager in managers { await manager.flush(timeout: .seconds(1)) }
        managers = []
        servers.forEach { $0.stop() }
        servers = []
        session?.tearDown()
        session = nil
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        try? FileManager.default.removeItem(at: directory)
    }

    /// A server whose `/hls/…` is the fixture folder.
    private func serve() async throws -> DownloadTestServer {
        let server = try DownloadTestServer(size: 1024)
        let root = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "hls", withExtension: nil), "no fixture folder in the bundle")
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        let files = (enumerator?.allObjects ?? []).compactMap { $0 as? URL }
        for file in files where (try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let relative = file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count)
            server.files["/hls" + relative] = try Data(contentsOf: file)
        }
        servers.append(server)
        try await server.ready()
        return server
    }

    private func url(_ server: DownloadTestServer, _ path: String) -> URL {
        server.url.deletingLastPathComponent().appending(path: "hls/" + path)
    }

    private func fetcher(for server: DownloadTestServer, space: UUID? = nil) async throws -> HLSFetcher {
        let session = try XCTUnwrap(session)
        return HLSFetcher(store: session.dataStore(forSpace: space ?? session.activeSpaceID), userAgent: "LunaTest/1", page: server.url)
    }

    private func makeManager() -> DownloadManager {
        let manager = DownloadManager()
        managers.append(manager)
        return manager
    }

    private func setCookie(_ value: String, in store: WKWebsiteDataStore) async throws {
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: "127.0.0.1", .path: "/", .name: "space", .value: value
        ]))
        await store.httpCookieStore.setCookie(cookie)
    }

    private func leftovers() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.contains("lunadownload") || $0.hasPrefix(".") }.sorted()
    }

    private func until(seconds: Double = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }
}
