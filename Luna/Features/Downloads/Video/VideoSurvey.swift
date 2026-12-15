//
//  VideoSurvey.swift
//  Luna
//
//  Before the picker: the playlists a page loaded, read out in a world of
//  their own (`VideoDetect`), fetched with the Space's cookies
//  (`HLSFetcher`), and turned into the qualities a grab can fetch
//  (`VideoSurvey`). Every playlist a quality needs is read here, so an
//  encrypted or live one is refused before anything is offered.
//

import BrowserKit
import Foundation
import WebKit

/// One quality of one video: its media playlist and, when the audio is
/// separate, the audio rendition's.
struct VideoQuality: Equatable, Sendable {
    let video: URL
    let audio: URL?
    let bandwidth: Int
    let height: Int?

    /// "1080p" when the multivariant says; a playlist on its own says nothing.
    var title: String {
        if let height { return "\(height)p" }
        if bandwidth > 0 {
            let megabits = (Double(bandwidth) / 1_000_000).formatted(.number.precision(.fractionLength(1)))
            return String(localized: "\(megabits) Mbps")
        }
        return String(localized: "Download Video")
    }
}

/// One video on the page, best quality first.
struct VideoOffer: Equatable, Sendable {
    let qualities: [VideoQuality]
}

// MARK: - Finding them

@MainActor
enum VideoDetect {

    /// Playlists read from one page. More are a page of thumbnails, each a
    /// preview, and fetching them all would hold the picker up.
    nonisolated static let maxPlaylists = 8

    private static let world = WKContentWorld.world(name: "luna-video-detect")

    /// What the page fetched (hls.js and its kind, through `fetch` or XHR),
    /// and what a `video` or `source` names (Safari's own player, whose
    /// requests come from the media process and never reach the timeline).
    private static let script = """
    const found = new Set();
    const types = ['application/x-mpegurl', 'application/vnd.apple.mpegurl', 'audio/mpegurl'];
    const add = (value, type) => {
      if (typeof value !== 'string' || value === '') return;
      try {
        const url = new URL(value, location.href);
        if (!['http:', 'https:'].includes(url.protocol)) return;
        if (url.pathname.toLowerCase().endsWith('.m3u8') || types.includes((type || '').toLowerCase())) found.add(url.href);
      } catch (e) {}
    };
    for (const entry of performance.getEntriesByType('resource')) add(entry.name);
    for (const element of document.querySelectorAll('video, source')) {
      add(element.getAttribute('src'), element.getAttribute('type'));
      add(element.currentSrc);
    }
    return Array.from(found).slice(0, max);
    """

    /// The main frame's playlists, resolved. Empty when the page runs no
    /// script or the call fails.
    static func playlists(in webView: WKWebView) async -> [URL] {
        let value = try? await webView.callAsyncJavaScript(
            script, arguments: ["max": maxPlaylists], in: nil, contentWorld: world
        )
        return (value as? [String] ?? []).compactMap(URL.init(string:))
    }
}

// MARK: - Fetching with the Space's cookies

/// Playlists and segments fetched outside WebKit, the way `SegmentedDownload`
/// fetches slices: the Space's cookies by hand, the page's user agent, and
/// the Referer WebKit's policy would send. An actor, so segments fetched side
/// by side share one cookie jar read once.
actor HLSFetcher {

    enum Failure: Error {
        case status(Int)
        case notHTTP
        case notText
    }

    private let store: WKWebsiteDataStore
    private let userAgent: String
    private let page: URL?
    private let session: URLSession
    private var jar: HTTPCookieStorage?

    init(store: WKWebsiteDataStore, userAgent: String, page: URL?) {
        self.store = store
        self.userAgent = userAgent
        self.page = page
        session = URLSession(configuration: SegmentedDownload.configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func text(from url: URL) async throws -> String {
        guard let text = String(data: try await data(from: url), encoding: .utf8) else { throw Failure.notText }
        return text
    }

    /// The body of `url`, or the bytes of it `range` names.
    func data(from url: URL, range: Range<Int64>? = nil) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let referer = DownloadManager.referer(from: page, to: url) { request.setValue(referer, forHTTPHeaderField: "Referer") }
        for (name, value) in HTTPCookie.requestHeaderFields(with: await cookies(for: url)) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let range { request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range") }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.notHTTP }
        guard (200 ..< 300).contains(http.statusCode) else { throw Failure.status(http.statusCode) }
        // A server that ignores `Range` sends the whole file; the part is cut
        // out of it here.
        if let range, http.statusCode == 200 {
            guard data.count >= Int(range.upperBound) else { throw Failure.status(http.statusCode) }
            return data.subdata(in: Int(range.lowerBound) ..< Int(range.upperBound))
        }
        return data
    }

    /// Foundation's own matching, as `WKWebsiteDataStore.cookies(for:)`
    /// does, over a jar read once rather than once per segment.
    private func cookies(for url: URL) async -> [HTTPCookie] {
        if jar == nil, let matcher = URLSessionConfiguration.ephemeral.httpCookieStorage {
            for cookie in await store.loadedCookies() { matcher.setCookie(cookie) }
            jar = matcher
        }
        return jar?.cookies(for: url) ?? []
    }
}

private final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(SliceSink.redirect(request, from: task))
    }
}

// MARK: - Turning them into qualities

enum VideoSurvey {

    /// The videos among `candidates`, each with the qualities it offers.
    /// A variant a multivariant playlist lists is not a video of its own, so
    /// a page that loaded both shows one. Throws when nothing could be offered and the
    /// reason is one to tell: protected, live, or unreadable.
    static func offers(from candidates: [URL], fetcher: HLSFetcher) async throws(HLS.Refusal) -> [VideoOffer] {
        var multivariants: [HLS.Multivariant] = []
        var media: [URL] = []
        var refusal: HLS.Refusal?
        for url in candidates.prefix(VideoDetect.maxPlaylists) {
            switch await read(url, with: fetcher) {
            case let .success(.multivariant(multivariant)): multivariants.append(multivariant)
            case .success(.media): media.append(url)
            case let .failure(reason): refusal = worse(refusal, reason)
            }
        }
        var offers: [VideoOffer] = []
        var listed: Set<URL> = []
        for multivariant in multivariants {
            let qualities = await qualities(of: multivariant, with: fetcher, listed: &listed, refusal: &refusal)
            if !qualities.isEmpty { offers.append(VideoOffer(qualities: qualities)) }
        }
        for url in media where !listed.contains(url) {
            offers.append(VideoOffer(qualities: [VideoQuality(video: url, audio: nil, bandwidth: 0, height: nil)]))
        }
        if offers.isEmpty, let refusal, refusal != .notAPlaylist { throw refusal }
        return offers
    }

    /// The variants worth offering, each with its audio. The variant's and
    /// its audio's own playlists carry the keys and the end marker, so each
    /// is read before it is offered.
    private static func qualities(
        of multivariant: HLS.Multivariant,
        with fetcher: HLSFetcher,
        listed: inout Set<URL>,
        refusal: inout HLS.Refusal?
    ) async -> [VideoQuality] {
        var qualities: [VideoQuality] = []
        for variant in best(of: multivariant.variants) {
            let audio = multivariant.audio(for: variant)?.url
            let playlists = [variant.url, audio].compactMap(\.self)
            listed.formUnion(playlists)
            var clear = true
            for url in playlists {
                guard case let .failure(reason) = await read(url, with: fetcher) else { continue }
                refusal = worse(refusal, reason)
                clear = false
            }
            guard clear else { continue }
            let height = variant.resolution?.height
            qualities.append(VideoQuality(video: variant.url, audio: audio, bandwidth: variant.bandwidth, height: height))
        }
        return qualities
    }

    private static func read(_ url: URL, with fetcher: HLSFetcher) async -> Result<HLS.Playlist, HLS.Refusal> {
        guard let text = try? await fetcher.text(from: url) else { return .failure(.unreadable) }
        do {
            return .success(try HLS.parse(text, base: url))
        } catch {
            return .failure(error)
        }
    }

    /// One variant per height, the highest bitrate of each, tallest first.
    /// Variants without a resolution follow, by bitrate.
    private static func best(of variants: [HLS.Variant]) -> [HLS.Variant] {
        var byHeight: [Int: HLS.Variant] = [:]
        var unsized: [HLS.Variant] = []
        for variant in variants {
            guard let height = variant.resolution?.height else {
                if !unsized.contains(where: { $0.url == variant.url }) { unsized.append(variant) }
                continue
            }
            if (byHeight[height]?.bandwidth ?? -1) < variant.bandwidth { byHeight[height] = variant }
        }
        let sized = byHeight.keys.sorted(by: >).compactMap { byHeight[$0] }
        return sized + unsized.sorted { $0.bandwidth > $1.bandwidth }
    }

    /// The reason worth telling when several playlists failed.
    private static func worse(_ current: HLS.Refusal?, _ next: HLS.Refusal) -> HLS.Refusal {
        let order: [HLS.Refusal] = [.encrypted, .live, .unreadable, .notAPlaylist]
        guard let current else { return next }
        return order.firstIndex(of: next)! < order.firstIndex(of: current)! ? next : current
    }
}
