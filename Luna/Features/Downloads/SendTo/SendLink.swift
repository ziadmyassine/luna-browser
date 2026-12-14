//
//  SendLink.swift
//  Luna
//
//  The link menu's Send Link to Motrix / aria2: the link, the Space's cookies
//  for it, the page's user agent and Referer go to the download manager, and
//  a toast says whether it took them.
//

import AppKit
import WebKit

@MainActor
enum SendLink {

    static var menuTitle: String { String(localized: "Send Link to \(Aria2RPC.app.name)") }

    static func send(_ link: URL?, from webView: WKWebView, in window: NSWindow?) {
        let app = Aria2RPC.app
        guard let link, Aria2RPC.canSend(URLRequest(url: link)) else {
            return PageToast.sendLinkRefused(app).show(in: window)
        }
        // Before the link is followed: without the secret nothing goes anywhere.
        guard let secret = Aria2Secret.read() else {
            return PageToast.sendLink(.failure(.noSecret), to: app, port: Aria2RPC.port, name: "").show(in: window)
        }
        let port = Aria2RPC.port
        let store = webView.configuration.websiteDataStore
        let userAgent = DownloadManager.userAgent(of: webView)
        let page = webView.url
        Task { @MainActor in
            let result: Result<String, Aria2RPC.Failure>
            var name = link.host() ?? ""
            switch await Aria2RPC.prepare(link, store: store, userAgent: userAgent, page: page) {
            case let .success(job):
                name = job.out ?? job.url.host() ?? name
                result = await Aria2RPC.send(job, secret: secret, port: port)
            case let .failure(failure):
                result = .failure(failure)
            }
            PageToast.sendLink(result, to: app, port: port, name: name).show(in: window)
        }
    }
}

extension PageToast {

    static func sendLinkRefused(_ app: Aria2RPC.App) -> PageToast {
        PageToast(
            symbol: "arrow.down.circle",
            text: String(localized: "Can’t send this link to \(app.name)"),
            detail: String(localized: "Only http and https links")
        )
    }

    static func sendLink(_ result: Result<String, Aria2RPC.Failure>, to app: Aria2RPC.App, port: Int, name: String) -> PageToast {
        let symbol = "arrow.down.circle"
        switch result {
        case .success:
            return PageToast(symbol: symbol, text: String(localized: "Sent to \(app.name)"), detail: name)
        case .failure(.notRunning):
            let detail = String(localized: "Port \(String(port))")
            return PageToast(symbol: symbol, text: String(localized: "\(app.name) isn’t running"), detail: detail)
        case .failure(.noSecret):
            return PageToast(symbol: symbol, text: String(localized: "Add \(app.name)’s RPC secret in Settings"))
        case .failure(.refusedSecret):
            return PageToast(symbol: symbol, text: String(localized: "\(app.name) didn’t accept the RPC secret"))
        case .failure(.notHTTP):
            return sendLinkRefused(app)
        case .failure(.badPort):
            return PageToast(symbol: symbol, text: String(localized: "Set a port from 1024 to 65535 in Settings"))
        case .failure(.failed(let reason)):
            return PageToast(symbol: symbol, text: String(localized: "Couldn’t send to \(app.name)"), detail: reason)
        }
    }
}
