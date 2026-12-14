//
//  LinkHarvest.swift
//  Luna
//
//  "Download all links of type X": the page's links read out in a world of
//  their own, sorted into file types, and handed to the queue. The picker
//  that sits between the two is `LinkPicker`.
//

import Foundation
import WebKit

@MainActor
enum LinkHarvest {

    /// The links of one file type, in the order the page lists them.
    struct Group: Equatable {
        /// Lower-cased, without the dot.
        let fileExtension: String
        let urls: [URL]
    }

    /// Types offered at once: the picker is a pop-out, and past this many
    /// rows it runs off a laptop screen. The commonest are kept.
    static let maxTypes = 8

    /// Links read from one page. A page with more than this is an index of a
    /// whole archive, and the queue would hold them for hours.
    static let maxLinks = 2000

    /// Extensions a server answers with a page rather than a file.
    private static let pageExtensions: Set<String> = [
        "html", "htm", "xhtml", "shtml", "php", "asp", "aspx", "jsp", "jspx", "cgi", "cfm", "pl"
    ]

    /// Its own world, so a page that redefines `Array.from` or
    /// `document.links` cannot change what is read, and nothing here is
    /// visible to the page.
    private static let world = WKContentWorld.world(name: "luna-link-harvest")

    /// `document.links` is every `a` and `area` with an `href`, already
    /// resolved against the page. An SVG `a` has an object there, not a string.
    private static let script = """
    const hrefs = [];
    for (const link of document.links) {
      if (typeof link.href === 'string') hrefs.push(link.href);
      if (hrefs.length >= max) break;
    }
    return hrefs;
    """

    /// The main frame's links, resolved, in page order. Empty when the page
    /// runs no script (WebKit's PDF viewer) or the call fails.
    static func harvest(in webView: WKWebView) async -> [String] {
        let value = try? await webView.callAsyncJavaScript(
            script, arguments: ["max": maxLinks], in: nil, contentWorld: world
        )
        return value as? [String] ?? []
    }

    /// The links worth downloading, by type, commonest first: http(s) only,
    /// each once whatever its fragment, nothing that points back at `page`,
    /// and nothing without a file extension or with a page's.
    static func groups(from hrefs: [String], page: URL?) -> [Group] {
        let here = page.flatMap(withoutFragment)
        var seen: Set<URL> = []
        var byType: [String: [URL]] = [:]
        var order: [String] = []
        for href in hrefs {
            guard let parsed = URL(string: href), let url = withoutFragment(parsed),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  url != here, let type = fileExtension(of: url), seen.insert(url).inserted
            else { continue }
            if byType[type] == nil { order.append(type) }
            byType[type, default: []].append(url)
        }
        let groups = order.map { Group(fileExtension: $0, urls: byType[$0] ?? []) }
        return Array(groups.sorted { lhs, rhs in
            lhs.urls.count != rhs.urls.count ? lhs.urls.count > rhs.urls.count : lhs.fileExtension < rhs.fileExtension
        }.prefix(maxTypes))
    }

    /// A short run of letters and digits after the last dot; a longer one is
    /// part of a name ("v1.2-final"), not a type.
    private static func fileExtension(of url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        guard (1 ... 8).contains(ext.count), ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              !pageExtensions.contains(ext)
        else { return nil }
        return ext
    }

    static func withoutFragment(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.fragment = nil
        return components.url
    }
}

// MARK: - Starting them

extension DownloadManager {

    /// One row per link, all waiting their turn; the queue starts them three
    /// at a time through `startDownload(using:)`, so each stays WebKit's and
    /// carries the Space's cookies. The page goes as Referer, which a file
    /// host that checks it wants. WebKit sends the page's origin only, as its
    /// policy does for a request no document made (measured on macOS 26.5).
    ///
    /// Started from a batch, the rows do not throw themselves at the
    /// Downloads button one by one; the caller opens the list once.
    @discardableResult
    func enqueue(_ urls: [URL], from page: URL?, inSpace spaceID: UUID?, session: BrowserSession?) -> [DownloadItem] {
        let referer = page.flatMap(LinkHarvest.withoutFragment).flatMap { url in
            ["http", "https"].contains(url.scheme?.lowercased() ?? "") ? url : nil
        }
        let items = urls.map { url in
            var request = URLRequest(url: url)
            // The policy's own value, because the segmented path sends the
            // request's Referer as it is and the database keeps it.
            if let value = Self.referer(from: referer, to: url) { request.setValue(value, forHTTPHeaderField: "Referer") }
            let item = DownloadItem(
                request: request,
                pageURL: page,
                filename: DownloadDestination.sanitize(url.lastPathComponent),
                spaceID: spaceID,
                session: session
            )
            item.announcesItself = false
            item.queue(resumeData: nil)
            queue.park(item.id)
            return item
        }
        // Newest first, so the first link the page lists ends up on top.
        for item in items.reversed() { add(item) }
        promote()
        return items
    }
}
