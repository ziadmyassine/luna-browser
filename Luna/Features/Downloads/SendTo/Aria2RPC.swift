//
//  Aria2RPC.swift
//  Luna
//
//  Send Link to Motrix / aria2: a link handed to a download manager over
//  aria2's JSON-RPC (`aria2.addUri`), which Motrix speaks too because it runs
//  aria2 underneath. Only to 127.0.0.1, only with the RPC secret, and only a
//  plain GET of an http(s) URL: a POST's body, a blob or a data URL cannot be
//  re-fetched by another app.
//
//  Protocol, from the aria2 manual (doc/manual-src/en/aria2c.rst): the secret
//  goes first as `"token:<secret>"`; options are a struct of strings, and
//  `header` takes a list. Default ports: aria2 6800 (`--rpc-listen-port`),
//  Motrix 16800 (`engine-settings.ts`, where its secret is also seeded).
//
//  The cookies ride in `header`, which aria2 also sends after a redirect to
//  another host. aria2 has no per-request cookie jar to hand them to instead.
//

import Foundation
import WebKit

enum Aria2RPC {

    static let enabledKey = "downloads.sendTo.enabled"
    static let appKey = "downloads.sendTo.app"
    static let portKey = "downloads.sendTo.port"

    /// Fixed. A download manager elsewhere on the network would receive the
    /// Space's cookies and the secret, so there is no setting for it.
    static let host = "127.0.0.1"

    enum App: String, CaseIterable {
        case motrix, aria2

        var name: String {
            switch self {
            case .motrix: "Motrix"
            case .aria2: "aria2"
            }
        }

        var defaultPort: Int {
            switch self {
            case .motrix: 16800
            case .aria2: 6800
            }
        }
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var app: App { UserDefaults.standard.string(forKey: appKey).flatMap(App.init) ?? .motrix }

    static var port: Int {
        let stored = UserDefaults.standard.integer(forKey: portKey)
        return stored == 0 ? app.defaultPort : stored
    }

    /// aria2's own bounds for `--rpc-listen-port`.
    static let ports = 1024 ... 65535

    static func endpoint(port: Int) -> URL? {
        guard ports.contains(port) else { return nil }
        return URL(string: "http://\(host):\(port)/jsonrpc")
    }

    /// A request another app can repeat from its URL alone.
    static func canSend(_ request: URLRequest) -> Bool {
        guard let url = request.url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host() != nil else { return false }
        let method = request.httpMethod?.uppercased() ?? "GET"
        return method == "GET" && request.httpBody == nil && request.httpBodyStream == nil
    }

    /// What `aria2.addUri` is given: the URL and the headers WebKit would
    /// have sent with it.
    struct Job: Equatable {
        let url: URL
        var headers: [String] = []
        var out: String?
    }

    /// The Space's cookies for `url` only (Foundation's matching, through
    /// `cookies(for:)`), the page's user agent and the Referer WebKit's
    /// policy would send.
    @MainActor
    static func job(for url: URL, store: WKWebsiteDataStore, userAgent: String, page: URL?) async -> Job {
        let cookies = await store.cookies(for: url)
        var headers: [String] = []
        if let cookie = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], !cookie.isEmpty {
            headers.append("Cookie: \(cookie)")
        }
        headers.append("User-Agent: \(userAgent)")
        if let referer = DownloadManager.referer(from: page, to: url) { headers.append("Referer: \(referer)") }
        return Job(url: url, headers: headers, out: fileName(for: url))
    }

    /// The link's last path component when it reads as a file name. Without
    /// one aria2 names the file itself, from Content-Disposition, which beats
    /// naming it `download` or `view`.
    static func fileName(for url: URL) -> String? {
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), !name.contains("/"), !(url.pathExtension.isEmpty) else { return nil }
        return name
    }

    static func body(_ job: Job, secret: String, id: String = UUID().uuidString) throws -> Data {
        var options: [String: Any] = [:]
        if !job.headers.isEmpty { options["header"] = job.headers }
        if let out = job.out { options["out"] = out }
        let request: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": "aria2.addUri",
            "params": ["token:\(secret)", [job.url.absoluteString], options]
        ]
        return try JSONSerialization.data(withJSONObject: request)
    }

    enum Failure: Error, Equatable {
        case noSecret
        case badPort
        /// Nothing listening: the app is not running, or not on this port.
        case notRunning
        case refusedSecret
        case failed(String)
    }

    /// Posts `job`; the GID aria2 gave it on success.
    static func send(_ job: Job, secret: String?, port: Int) async -> Result<String, Failure> {
        guard let secret, !secret.isEmpty else { return .failure(.noSecret) }
        guard let endpoint = endpoint(port: port) else { return .failure(.badPort) }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try body(job, secret: secret)
        } catch {
            return .failure(.failed(String(localized: "Couldn’t build the request")))
        }
        guard request.url?.host() == host else { return .failure(.badPort) }
        do {
            let (data, response) = try await session.data(for: request)
            return answer(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.code == .cannotConnectToHost || error.code == .networkConnectionLost {
            return .failure(.notRunning)
        } catch {
            return .failure(.failed(error.localizedDescription))
        }
    }

    /// aria2 answers a wrong secret with an error whose message is
    /// `Unauthorized` (src/RpcMethod.cc).
    static func answer(_ data: Data, status: Int) -> Result<String, Failure> {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let gid = object?["result"] as? String, status == 200 { return .success(gid) }
        if let message = (object?["error"] as? [String: Any])?["message"] as? String {
            return .failure(message == "Unauthorized" ? .refusedSecret : .failed(message))
        }
        return .failure(.failed(HTTPURLResponse.localizedString(forStatusCode: status)))
    }

    /// No proxy, no cookies, no cache and no redirects: the request carries
    /// the secret and must reach 127.0.0.1 and nothing else.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration, delegate: RedirectRefusal(), delegateQueue: nil)
    }()

    private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
