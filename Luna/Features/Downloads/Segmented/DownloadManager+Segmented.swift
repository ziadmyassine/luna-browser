//
//  DownloadManager+Segmented.swift
//  Luna
//
//  Where a download leaves WebKit for `SegmentedDownload`, and comes back to
//  it: the opt-in three-slice start, the one-slice append that continues what
//  a crash or a pause left on disk, and the hand-back when a server will not
//  serve ranges. A segmented download is one row and holds one of the
//  queue's slots, like any other.
//

import BrowserKit
import Foundation
import WebKit

/// A segmented download and what mirrors it while it runs.
@MainActor
struct SegmentedRun {
    let download: SegmentedDownload
    let publisher: FileProgressPublisher?
    let observation: NSKeyValueObservation

    /// Stops the slices keeping their bytes; `done` once the last write landed.
    func stop(then done: @escaping () -> Void) {
        end()
        download.stop(then: done)
    }

    func end() {
        observation.invalidate()
        publisher?.unpublish()
    }
}

extension DownloadManager {

    /// From `DownloadTask` once the destination is decided: whether the file
    /// is fetched in slices instead. True means WebKit's request is cancelled
    /// and the row is this path's. Only with a free slot: a download over the
    /// cap stays with WebKit, which can park it.
    func segment(_ task: DownloadTask, response: URLResponse, destination: URL, partial: URL) -> Bool {
        let item = task.item
        let candidate = SegmentGate.Candidate(
            isEnabled: UserDefaults.standard.bool(forKey: SegmentGate.enabledKey),
            method: item.request?.httpMethod,
            isPrivate: item.isPrivate,
            response: response,
            bytesPerSecond: lastBytesPerSecond
        )
        guard !item.staysWithWebKit,
              queue.hasRoom(running: running - 1),
              SegmentGate.allows(candidate),
              let source = response.url,
              let store = spaceStore(of: item) ?? task.download.webView?.configuration.websiteDataStore
        else { return false }
        release(task)
        item.willWrite(to: destination, partial: partial, progress: nil, response: response)
        SegmentedDownload.remove(partial: partial)
        let total = response.expectedContentLength
        let slices = SegmentedDownload.fresh(partial: partial, total: total)
        run(item, slices: slices, from: source, store: store, userAgent: Self.userAgent(of: task.download.webView))
        started(item)
        return true
    }

    /// Continues a download with no resume data from the bytes on disk: a
    /// paused segmented one, or one a crash left. Outside WebKit even with the
    /// setting off, because the alternative is starting from the first byte.
    func continueSegments(of item: DownloadItem, through webView: WKWebView) -> Bool {
        guard !item.staysWithWebKit, !item.isPrivate, item.isResumable,
              let request = item.request, (request.httpMethod ?? "GET") == "GET",
              let source = item.sourceURL ?? request.url,
              let partial = item.partialURL,
              let slices = SegmentedDownload.onDisk(partial: partial, total: item.totalBytes)
        else { return false }
        let store = webView.configuration.websiteDataStore
        run(item, slices: slices, from: source, store: store, userAgent: Self.userAgent(of: webView))
        persistence?.save(item)
        return true
    }

    private func run(
        _ item: DownloadItem,
        slices: [SegmentedDownload.Slice],
        from source: URL,
        store: WKWebsiteDataStore,
        userAgent: String
    ) {
        guard let partial = item.partialURL, let total = slices.last?.range.upperBound else { return }
        let download = SegmentedDownload(total: total, partial: partial, slices: slices) { [weak self, weak item] outcome in
            guard let self, let item else { return }
            ended(item, outcome)
        }
        item.resumed(progress: download.progress)
        let publisher = FileProgressPublisher(mirroring: download.progress, fileURL: partial, icon: item.icon) { [weak self, weak item] in
            guard let self, let item else { return }
            cancelSegments(of: item)
        }
        // Updated on the main actor by `SegmentedDownload.handle`.
        let observation = download.progress.observe(\.fractionCompleted) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.progressChanged() }
        }
        segments[item.id] = SegmentedRun(download: download, publisher: publisher, observation: observation)
        var headers = ["User-Agent": userAgent]
        if let referer = Self.referer(for: item, to: source) { headers["Referer"] = referer }
        download.start(from: source, headers: headers, validator: Self.validator(of: item) ?? "", store: store)
        onChange?()
    }

    func pauseSegments(of item: DownloadItem) {
        segments[item.id]?.stop { [weak self, weak item] in
            guard let self, let item, segments.removeValue(forKey: item.id) != nil else { return }
            item.pause(resumeData: nil)
            persistence?.save(item)
            onChange?()
            promote()
        }
    }

    /// Finder's or the Dock's cancel. The bytes stay for Retry, as WebKit's do.
    private func cancelSegments(of item: DownloadItem) {
        segments[item.id]?.stop { [weak self, weak item] in
            guard let self, let item, segments.removeValue(forKey: item.id) != nil else { return }
            item.fail(.user, resumeData: nil)
            persistence?.save(item)
            onChange?()
            promote()
        }
    }

    private func ended(_ item: DownloadItem, _ outcome: SegmentedDownload.Outcome) {
        // A pause got there first.
        guard let run = segments.removeValue(forKey: item.id) else { return }
        run.end()
        switch outcome {
        case .finished:
            complete(item)
        case let .failed(reason):
            item.fail(reason, resumeData: nil)
            persistence?.save(item)
            onChange?()
            promote()
        case .refused:
            // The file changed, or the server does not do ranges after all:
            // WebKit fetches it whole. Paused first, so a start that cannot
            // happen leaves a row Retry can start.
            if let partial = item.partialURL { SegmentedDownload.remove(partial: partial) }
            item.stayWithWebKit()
            item.pause(resumeData: nil)
            retry(item)
        }
    }

    // MARK: What the slices send

    func spaceStore(of item: DownloadItem) -> WKWebsiteDataStore? {
        guard let session = item.session, let spaceID = item.spaceID else { return nil }
        return session.dataStore(forSpace: spaceID)
    }

    /// For `If-Range`: a strong ETag, else the date.
    private static func validator(of item: DownloadItem) -> String? {
        if let etag = item.etag, !etag.isEmpty, !etag.hasPrefix("W/") { return etag }
        return item.lastModified
    }

    /// The string WebKit sends from `webView`, built the way `WebViewFactory`
    /// builds it.
    static func userAgent(of webView: WKWebView?) -> String {
        if let custom = webView?.customUserAgent, !custom.isEmpty { return custom }
        return "\(WebViewFactory.webKitBase) \(WebViewFactory.applicationNameForUserAgent)"
    }

    /// WebKit's default policy, `strict-origin-when-cross-origin`: the page in
    /// full to its own origin, the origin alone to another, nothing from
    /// https to http. The request's own Referer wins.
    static func referer(for item: DownloadItem, to source: URL) -> String? {
        if let referer = item.request?.value(forHTTPHeaderField: "Referer") { return referer }
        return referer(from: item.pageURL, to: source)
    }

    nonisolated static func referer(from page: URL?, to source: URL) -> String? {
        guard let page, let scheme = page.scheme, let host = page.host() else { return nil }
        if scheme == "https", source.scheme == "http" { return nil }
        let port = page.port.map { ":\($0)" } ?? ""
        let sameOrigin = scheme == source.scheme && host == source.host() && page.port == source.port
        guard !sameOrigin else {
            var components = URLComponents(url: page, resolvingAgainstBaseURL: false)
            components?.fragment = nil
            components?.user = nil
            components?.password = nil
            return components?.string
        }
        return "\(scheme)://\(host)\(port)/"
    }
}
