//
//  Aria2RPCTests.swift
//  LunaTests
//
//  Send Link to Motrix / aria2: the `aria2.addUri` body, which cookies go,
//  which links are refused, the 127.0.0.1 lock, the secret, and the call made
//  against `DownloadTestServer` standing in for aria2's JSON-RPC.
//

import WebKit
import XCTest
@testable import Luna

@MainActor
final class Aria2RPCTests: XCTestCase {

    private let link = URL(string: "https://files.example/reports/q3.pdf")!

    private func job() -> Aria2RPC.Job {
        Aria2RPC.Job(url: link, headers: ["Cookie: a=1", "User-Agent: Luna", "Referer: https://files.example/"], out: "q3.pdf")
    }

    private func decoded(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testTheSecretGoesFirstAndTheHeadersAsAList() throws {
        let request = try decoded(Aria2RPC.body(job(), secret: "s3cret", id: "7"))
        XCTAssertEqual(request["jsonrpc"] as? String, "2.0")
        XCTAssertEqual(request["id"] as? String, "7")
        XCTAssertEqual(request["method"] as? String, "aria2.addUri")
        let params = try XCTUnwrap(request["params"] as? [Any])
        XCTAssertEqual(params.count, 3)
        XCTAssertEqual(params[0] as? String, "token:s3cret")
        XCTAssertEqual(params[1] as? [String], [link.absoluteString])
        let options = try XCTUnwrap(params[2] as? [String: Any])
        XCTAssertEqual(options["header"] as? [String], ["Cookie: a=1", "User-Agent: Luna", "Referer: https://files.example/"])
        XCTAssertEqual(options["out"] as? String, "q3.pdf")
    }

    func testOnlyTheLinksOwnCookiesGo() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let jar = [("files.example", "mine", "/"), ("other.example", "theirs", "/"), ("files.example", "elsewhere", "/admin")]
        for (domain, name, path) in jar {
            let cookie = try XCTUnwrap(HTTPCookie(properties: [.domain: domain, .path: path, .name: name, .value: "1"]))
            await store.httpCookieStore.setCookie(cookie)
        }
        let page = URL(string: "https://files.example/reports/")!
        let made = await Aria2RPC.job(for: link, store: store, userAgent: "Luna UA", page: page)

        XCTAssertEqual(made.headers, ["Cookie: mine=1", "User-Agent: Luna UA", "Referer: https://files.example/reports/"])
        XCTAssertEqual(made.out, "q3.pdf")
    }

    /// aria2 re-sends `header` after a redirect to another host, so the
    /// chain is followed here and aria2 is given where it ends, with that
    /// host's cookies and no others.
    func testARedirectToAnotherHostSendsTheFinalURLWithOnlyItsCookies() async throws {
        let (origin, target, rpc) = try await servers()
        defer { [origin, target, rpc].forEach { $0.stop() } }
        origin.redirects = ["/go": "http://localhost:\(target.port)/q3.pdf"]
        let store = try await store(["127.0.0.1": "origin", "localhost": "target"])
        let link = URL(string: "http://127.0.0.1:\(origin.port)/go")!

        let job = try await Aria2RPC.prepare(link, store: store, userAgent: "Luna UA", page: nil).get()
        _ = await Aria2RPC.send(job, secret: "s3cret", port: rpc.port)

        let params = try XCTUnwrap(decoded(XCTUnwrap(rpc.posts.first))["params"] as? [Any])
        XCTAssertEqual(params[1] as? [String], ["http://localhost:\(target.port)/q3.pdf"])
        let headers = try XCTUnwrap((params[2] as? [String: Any])?["header"] as? [String])
        XCTAssertFalse(headers.contains { $0.contains("origin=") }, "the first host's cookies went to aria2: \(headers)")
        XCTAssertTrue(headers.contains("Cookie: target=1"), "the final host's cookies are missing: \(headers)")
        XCTAssertEqual(origin.requests.first?["cookie"], "origin=1")
        XCTAssertEqual(target.requests.first?["cookie"], "target=1")
        XCTAssertEqual(target.requests.first?["user-agent"], "Luna UA")
    }

    func testAServerThatRefusesHEADIsAskedForOneByte() async throws {
        let (origin, target, rpc) = try await servers()
        defer { [origin, target, rpc].forEach { $0.stop() } }
        origin.redirects = ["/go": "http://localhost:\(target.port)/q3.pdf"]
        target.refusesHead = true
        let link = URL(string: "http://127.0.0.1:\(origin.port)/go")!

        let job = try await Aria2RPC.prepare(link, store: .nonPersistent(), userAgent: "Luna UA", page: nil).get()

        XCTAssertEqual(job.url.absoluteString, "http://localhost:\(target.port)/q3.pdf")
        XCTAssertEqual(target.requests.map { $0[":method"] }, ["HEAD", "GET"])
        XCTAssertEqual(target.requests.last?["range"], "bytes=0-0")
    }

    func testARedirectOutOfHTTPIsRefused() async throws {
        let (origin, target, rpc) = try await servers()
        defer { [origin, target, rpc].forEach { $0.stop() } }
        origin.redirects = ["/go": "magnet:?xt=urn:btih:0", "/file": "file:///etc/hosts", "/loop": "/loop"]

        let away = await Aria2RPC.prepare(
            URL(string: "http://127.0.0.1:\(origin.port)/go")!, store: .nonPersistent(), userAgent: "Luna UA", page: nil
        )
        let file = await Aria2RPC.prepare(
            URL(string: "http://127.0.0.1:\(origin.port)/file")!, store: .nonPersistent(), userAgent: "Luna UA", page: nil
        )
        let loop = await Aria2RPC.prepare(
            URL(string: "http://127.0.0.1:\(origin.port)/loop")!, store: .nonPersistent(), userAgent: "Luna UA", page: nil
        )

        XCTAssertEqual(away.failureValue, .notHTTP)
        // URLSession fails this one itself, before handing back the 3xx.
        XCTAssertNotNil(file.failureValue, "a redirect to a file was handed on")
        XCTAssertNotNil(loop.failureValue, "a redirect loop was handed on")
        XCTAssertEqual(origin.requests.count(where: { $0[":path"] == "/loop" }), Aria2RPC.maxRedirects + 1)
    }

    func testANameIsSentOnlyWhenTheLinkEndsInAFile() {
        XCTAssertEqual(Aria2RPC.fileName(for: URL(string: "https://a.example/x/movie.mkv?sig=1")!), "movie.mkv")
        XCTAssertNil(Aria2RPC.fileName(for: URL(string: "https://a.example/download?id=4")!))
        XCTAssertNil(Aria2RPC.fileName(for: URL(string: "https://a.example/")!))
    }

    func testOnlyAPlainGetOfAnHTTPLinkIsOffered() {
        XCTAssertTrue(Aria2RPC.canSend(URLRequest(url: link)))
        XCTAssertTrue(Aria2RPC.canSend(URLRequest(url: URL(string: "http://a.example/f.zip")!)))
        var post = URLRequest(url: link)
        post.httpMethod = "POST"
        XCTAssertFalse(Aria2RPC.canSend(post))
        var withBody = URLRequest(url: link)
        withBody.httpBody = Data("x".utf8)
        XCTAssertFalse(Aria2RPC.canSend(withBody))
        for text in ["blob:https://a.example/5f1c", "data:text/plain,hi", "file:///etc/hosts", "ftp://a.example/f"] {
            XCTAssertFalse(Aria2RPC.canSend(URLRequest(url: URL(string: text)!)), text)
        }
    }

    /// The host is a constant: no setting, no argument. A port outside
    /// aria2's own range gives no endpoint at all.
    func testTheEndpointIsAlwaysLoopback() {
        for port in [1024, 6800, 16800, 65535] {
            XCTAssertEqual(Aria2RPC.endpoint(port: port)?.host(), "127.0.0.1")
            XCTAssertEqual(Aria2RPC.endpoint(port: port)?.path(), "/jsonrpc")
        }
        XCTAssertNil(Aria2RPC.endpoint(port: 80))
        XCTAssertNil(Aria2RPC.endpoint(port: 70000))
    }

    /// A redirect would carry the secret and the cookies to whatever it names.
    func testARedirectIsNotFollowed() async throws {
        let elsewhere = try DownloadTestServer()
        defer { elsewhere.stop() }
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        try await elsewhere.ready()
        server.rpcReply = (status: 307, body: "")
        server.rpcRedirect = "http://localhost:\(elsewhere.port)/jsonrpc"

        let result = await Aria2RPC.send(job(), secret: "s3cret", port: server.port)

        XCTAssertEqual(server.posts.count, 1)
        XCTAssertTrue(elsewhere.posts.isEmpty, "followed the redirect")
        XCTAssertNotNil(result.failureValue, "a redirect is not a success")
    }

    func testNothingIsSentWithoutASecret() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()

        let none = await Aria2RPC.send(job(), secret: nil, port: server.port)
        let empty = await Aria2RPC.send(job(), secret: "", port: server.port)

        XCTAssertEqual(none.failureValue, .noSecret)
        XCTAssertEqual(empty.failureValue, .noSecret)
        XCTAssertTrue(server.posts.isEmpty)
    }

    func testTheCallReachesTheServerAndReturnsTheGID() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()

        let result = await Aria2RPC.send(job(), secret: "s3cret", port: server.port)

        XCTAssertEqual(try result.get(), "2089b05ecca3d829")
        XCTAssertEqual(server.requests.last?[":path"], "/jsonrpc")
        XCTAssertEqual(server.requests.last?["content-type"], "application/json")
        XCTAssertNil(server.requests.last?["cookie"], "the RPC call itself carried cookies")
        let params = try XCTUnwrap(decoded(XCTUnwrap(server.posts.first))["params"] as? [Any])
        XCTAssertEqual(params.first as? String, "token:s3cret")
        XCTAssertEqual((params[2] as? [String: Any])?["header"] as? [String], job().headers)
    }

    func testAWrongSecretIsToldApart() async throws {
        let server = try DownloadTestServer()
        defer { server.stop() }
        try await server.ready()
        server.rpcReply = (status: 400, body: #"{"jsonrpc":"2.0","id":"1","error":{"code":1,"message":"Unauthorized"}}"#)

        let result = await Aria2RPC.send(job(), secret: "wrong", port: server.port)

        XCTAssertEqual(result.failureValue, .refusedSecret)
    }

    func testNothingListeningMeansTheAppIsNotRunning() async throws {
        let server = try DownloadTestServer()
        try await server.ready()
        let port = server.port
        server.stop()
        try await Task.sleep(for: .milliseconds(100))

        let result = await Aria2RPC.send(job(), secret: "s3cret", port: port)

        XCTAssertEqual(result.failureValue, .notRunning)
        XCTAssertEqual(
            PageToast.sendLink(result, to: .motrix, port: port, name: "q3.pdf").text,
            "Motrix isn’t running"
        )
    }

    /// A link's host, the host it redirects to, and aria2.
    private func servers() async throws -> (DownloadTestServer, DownloadTestServer, DownloadTestServer) {
        let servers = try (DownloadTestServer(), DownloadTestServer(), DownloadTestServer())
        try await servers.0.ready()
        try await servers.1.ready()
        try await servers.2.ready()
        servers.1.files = ["/q3.pdf": Data("%PDF".utf8)]
        return servers
    }

    /// One cookie per host, named for it.
    private func store(_ cookies: [String: String]) async throws -> WKWebsiteDataStore {
        let store = WKWebsiteDataStore.nonPersistent()
        for (domain, name) in cookies {
            let cookie = try XCTUnwrap(HTTPCookie(properties: [.domain: domain, .path: "/", .name: name, .value: "1"]))
            await store.httpCookieStore.setCookie(cookie)
        }
        return store
    }

    func testTheSecretRoundTripsThroughTheKeychain() {
        let service = "Luna tests \(UUID().uuidString)"
        defer { Aria2Secret.write("", service: service) }
        XCTAssertNil(Aria2Secret.read(service: service))
        XCTAssertTrue(Aria2Secret.write("first", service: service))
        XCTAssertTrue(Aria2Secret.write("second", service: service))
        XCTAssertTrue(Aria2Secret.exists(service: service))
        XCTAssertEqual(Aria2Secret.read(service: service), "second")
        XCTAssertTrue(Aria2Secret.write("", service: service))
        XCTAssertNil(Aria2Secret.read(service: service))
        XCTAssertFalse(Aria2Secret.exists(service: service))
    }

    func testTheLinkMenuOffersItBelowDownloadLinkedFileOnlyWhenOn() {
        let keys = [Aria2RPC.enabledKey, Aria2RPC.appKey]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach(UserDefaults.standard.removeObject(forKey:))
        let webView = LunaWebView(frame: .zero, configuration: WKWebViewConfiguration())
        func menu() -> NSMenu {
            let menu = NSMenu()
            for id in ["WKMenuItemIdentifierCopyLink", "WKMenuItemIdentifierDownloadLinkedFile", "WKMenuItemIdentifierShareMenu"] {
                let item = NSMenuItem(title: id, action: nil, keyEquivalent: "")
                item.identifier = NSUserInterfaceItemIdentifier(id)
                menu.addItem(item)
            }
            return menu
        }

        let off = menu()
        webView.offerSendLink(in: off)
        XCTAssertEqual(off.items.count, 3)

        UserDefaults.standard.set(true, forKey: Aria2RPC.enabledKey)
        let on = menu()
        webView.offerSendLink(in: on)
        XCTAssertEqual(on.items.map(\.title)[1 ... 2], ["WKMenuItemIdentifierDownloadLinkedFile", "Send Link to Motrix"])
        XCTAssertTrue(on.items[2].target === webView)

        // A private window's cookies and links stay out of another app's history.
        let secret = WKWebViewConfiguration()
        secret.websiteDataStore = .nonPersistent()
        let privateMenu = menu()
        LunaWebView(frame: .zero, configuration: secret).offerSendLink(in: privateMenu)
        XCTAssertEqual(privateMenu.items.count, 3, "offered in a private window")
    }

    func testOffUntilTurnedOnAndMotrixByDefault() {
        let keys = [Aria2RPC.enabledKey, Aria2RPC.appKey, Aria2RPC.portKey]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach(UserDefaults.standard.removeObject(forKey:))

        XCTAssertFalse(Aria2RPC.isEnabled)
        XCTAssertEqual(Aria2RPC.app, .motrix)
        XCTAssertEqual(Aria2RPC.port, 16800)
        UserDefaults.standard.set(Aria2RPC.App.aria2.rawValue, forKey: Aria2RPC.appKey)
        XCTAssertEqual(Aria2RPC.port, 6800)
    }
}

private extension Result {
    var failureValue: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}
