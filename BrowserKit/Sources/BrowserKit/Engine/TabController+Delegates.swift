import Foundation
import UniformTypeIdentifiers
import WebKit

// MARK: - WKNavigationDelegate (§4.2)

extension TabController: WKNavigationDelegate {

    /// The preferences form, for Develop ▸ Disable JavaScript; WebKit calls
    /// only this one when both are implemented, so the policy itself is below.
    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        preferences.allowsContentJavaScript = !WebViewFactory.isPageJavaScriptDisabled
        decidePolicy(for: navigationAction, in: webView) { decisionHandler($0, preferences) }
    }

    /// A link ⌘-clicked, or pressed with the middle button, is a new tab
    /// rather than this page going somewhere — `target="_blank"` included,
    /// which arrives here before `createWebViewWith`.
    ///
    /// ⌥ alone is §10.2's: the link opens in the other pane of a split, or
    /// makes one, when the delegate can. Otherwise it is an ordinary click.
    private func openedInNewTab(_ action: WKNavigationAction, url: URL) -> Bool {
        guard action.navigationType == .linkActivated else { return false }
        let modifiers = action.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers == .option, action.buttonNumber != 2 {
            return delegate?.tabController(self, wantsToOpenBeside: url) ?? false
        }
        guard action.modifierFlags.contains(.command) || action.buttonNumber == 2 else { return false }
        delegate?.tabController(self, wantsToOpenInNewTab: url, inBackground: !action.modifierFlags.contains(.shift))
        return true
    }

    /// §17's per-navigation work for a main-frame load: the pop-up guards, the
    /// rule lists and scripts for the site being entered, and §17.6's upgrade.
    /// - Returns: true when it has answered `decisionHandler` itself.
    private func decidedMainFrame(
        _ action: WKNavigationAction, to url: URL, in webView: WKWebView,
        decisionHandler: @MainActor (WKNavigationActionPolicy) -> Void
    ) -> Bool {
        if refusesOnProbation(action, to: url) || refusesTabUnder(action, to: url) {
            decisionHandler(.cancel)
            return true
        }
        applyPopupMode(to: webView)
        // §4.6. Measured: set here, it is the user agent this very request goes out
        // with, in the header and in `navigator.userAgent`. Recomputed from the
        // destination every main-frame navigation, so the Chrome Web Store's Chrome
        // UA is set on arrival and dropped on the way out by construction — no
        // enter/leave pair to strand a session on it.
        // ponytail: if the store flashes its "Install Chrome" header on first
        // paint, this set needs the cancel-then-reload the HTTPS upgrade uses
        // below; that is a live-store check the GUI app has to make.
        let agent = WebViewFactory.customUserAgent(for: url, in: sitePermissions)
        if webView.customUserAgent != agent { webView.customUserAgent = agent }
        ContentBlocker.shared.apply(
            to: webView.configuration.userContentController, host: url.host(), scope: sitePermissions
        )
        ContentBlocker.shared.noteNavigation()
        // §17.2. The rule lists above are swapped per navigation; the YouTube
        // script has to be too, and for the same reason — "disable blocking here"
        // has to mean here.
        refreshUserScriptsIfNeeded(host: url.host(), isFile: url.isFileURL)
        // §17.6. `preferredHTTPSNavigationPolicy` cannot do this: measured, both of
        // its values end an http-only navigation at `about:blank` with `didFinish`
        // and no delegate error, so there is no hook to put an interstitial on.
        // Luna upgrades and cancels itself instead. `bypassedURL` is the user having
        // already said "continue anyway" on the downgrade page.
        if case let .upgrade(upgraded) = ContentBlocker.shared.httpsDecision(for: url, in: sitePermissions),
           url != bypassedURL {
            decisionHandler(.cancel)
            load(upgraded)
            awaitUpgrade(upgraded, in: webView)
            return true
        }
        return false
    }

    /// HTTPS-first's patience: an upgraded load the site has not answered in
    /// `httpsFirstPatience` is given up for the http address. Under HTTPS-only
    /// the load runs its course and its failure shows the downgrade page.
    private func awaitUpgrade(_ upgraded: URL, in webView: WKWebView) {
        guard !ContentBlocker.shared.isHTTPSOnlyEnabled else { return }
        awaitingUpgrade = upgraded
        Task { @MainActor [weak self, weak webView] in
            try? await Task.sleep(for: .seconds(ContentBlocker.httpsFirstPatience))
            guard let self, let webView, self.awaitingUpgrade == upgraded else { return }
            self.awaitingUpgrade = nil
            guard let origin = ContentBlocker.shared.httpsFirstFallback(for: upgraded) else { return }
            webView.stopLoading()
            self.load(origin)
        }
    }

    /// An upgraded load that failed outright, HTTPS-first: the http address
    /// instead, with no error page and nothing reported.
    /// - Returns: whether it took the failure.
    private func fellBackFromUpgrade(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled),
              let failing = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL,
              let origin = ContentBlocker.shared.httpsFirstFallback(for: failing)
        else { return false }
        awaitingUpgrade = nil
        load(origin)
        return true
    }

    private func decidePolicy(
        for navigationAction: WKNavigationAction,
        in webView: WKWebView,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        // §15.2 — an <a download> link, decided before a response ever arrives.
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        // A link that opens its own tab, an extension's sign-in coming back
        // (`chrome.identity`), whose address is the answer, or a page crossing
        // between an extension and the web, which another view loads: nothing
        // loads here.
        if openedInNewTab(navigationAction, url: url) || ExtensionAuthFlows.finish(url, fromTab: id)
            || crossedExtensionBoundary(navigationAction, to: url, in: webView) {
            decisionHandler(.cancel)
            return
        }
        // §4.4 comes first, because `NavigationPolicy.disposition` would hand a
        // `luna://` URL straight to `.display` — which is right for Luna's own
        // navigation and wrong for a page that links to one.
        if url.scheme?.lowercased() == InternalPages.scheme {
            decisionHandler(decideInternalPage(url, navigationAction))
            return
        }
        // §17, main frame only — a sub-frame does not change the site the user is
        // on, and re-scoping the rule lists for one would disable blocking for the
        // whole page.
        // A Markdown fetch still in flight would land over whatever was asked for since.
        if navigationAction.targetFrame?.isMainFrame ?? false { markdownFetch?.cancel() }
        if navigationAction.targetFrame?.isMainFrame ?? false,
           decidedMainFrame(navigationAction, to: url, in: webView, decisionHandler: decisionHandler) {
            return
        }
        // §8.1. Typed URLs, links and new-tab opens all arrive here, so this one
        // check covers every route into a private window. Meeting the URL it last
        // reloaded to tracked again means the server redirected straight back, and
        // bouncing that would never end.
        if let cleaned = NavigationPolicy.trackingFreeTarget(
            for: navigationAction.request,
            isPersistentStore: webView.configuration.websiteDataStore.isPersistent,
            isMainFrame: navigationAction.targetFrame?.isMainFrame ?? false,
            navigationType: navigationAction.navigationType,
            currentURL: webView.url
        ), cleaned != lastTrackingStrip {
            decisionHandler(.cancel)
            lastTrackingStrip = cleaned
            load(cleaned)
            return
        }
        switch NavigationPolicy.disposition(for: url) {
        case .display:
            decisionHandler(.allow)
        case .block:
            decisionHandler(.cancel)
        case .external:
            // Answer WebKit first: policy decisions run in a modal-ish runloop mode and
            // the delegate is about to put UI on screen.
            decisionHandler(.cancel)
            delegate?.tabController(self, wantsToOpenExternally: url)
        }
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        onNavigationResponse?(navigationResponse)
        // The site answered the upgrade, so HTTPS-first stops waiting on it.
        if navigationResponse.isForMainFrame { awaitingUpgrade = nil }
        if navigationResponse.isForMainFrame, interceptMarkdown(navigationResponse.response, in: webView) {
            decisionHandler(.cancel)
            return
        }
        // A text file on this Mac WebKit has no viewer for — YAML, TOML, an
        // `.env` — is shown as the text it is. Handed to the downloader it was
        // copied into Downloads, which is not opening a file already here.
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType,
           let url = navigationResponse.response.url, let text = Self.localText(at: url) {
            decisionHandler(.cancel)
            // Simulated, not `load(_:mimeType:…baseURL:)`: a substitute-data
            // load adds no history entry, so Back skipped the file.
            let response = URLResponse(
                url: url, mimeType: "text/plain", expectedContentLength: text.count, textEncodingName: "utf-8"
            )
            webView.loadSimulatedRequest(URLRequest(url: url), response: response, responseData: text)
            return
        }
        // `value(forHTTPHeaderField:)`, not `allHeaderFields[…]` — the latter is a
        // case-sensitive dictionary lookup and servers send `content-disposition`.
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")
        let download = NavigationPolicy.shouldDownload(
            canShowMIMEType: navigationResponse.canShowMIMEType,
            contentDisposition: disposition,
            isForMainFrame: navigationResponse.isForMainFrame
        )
        decisionHandler(download ? .download : .allow)
        if navigationResponse.isForMainFrame, !download { noteMainFrameResponse(navigationResponse.response) }
    }

    /// The contents of a local text file, or nil for anything else. Capped at
    /// 16 MB: past that it is a log nobody reads in a browser, and the load is
    /// in memory.
    static func localText(at url: URL) -> Data? {
        guard isLocalText(url),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 16 << 20
        else { return nil }
        return try? Data(contentsOf: url)
    }

    static func isLocalText(_ url: URL) -> Bool {
        guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .text) && !type.conforms(to: .rtf) && !type.conforms(to: .html)
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        // §15.4 — no silent auto-downloads from background frames: a script
        // clicking `<a download>` in a hidden iframe of another site. Only this
        // path is held to a gesture. A download link that redirects to another
        // site loses its `download` attribute on the way, and WebKit loads the
        // new address in the frame instead, so the file comes back through the
        // response path below with no gesture on it; cancelled there, every
        // such link did nothing.
        //
        // A frame of the page's own site may: pdf.js's viewer is one, and it
        // clicks its `blob:` link only once the document's data has come back,
        // by when WebKit no longer counts the user's click. Measured on a
        // harness: that download arrives as not user-initiated and not the
        // main frame's, and a document viewer's Download did nothing.
        let frame = download.originatingFrame
        guard download.isUserInitiated || frame.isMainFrame || Self.sameSite(frame.securityOrigin, as: webView.url) else {
            download.cancel()
            warnOfBlockedDownload(in: webView)
            if let request = download.originalRequest {
                delegate?.tabController(self, didBlockDownload: request, from: frame.securityOrigin.host)
            }
            return
        }
        delegate?.tabController(self, didStartDownload: download)
    }

    /// Whether a frame's origin is the page's site: the same scheme and host.
    nonisolated static func sameSite(_ origin: WKSecurityOrigin, as page: URL?) -> Bool {
        guard let page, let host = page.host()?.lowercased(), !origin.host.isEmpty else { return false }
        return origin.host.lowercased() == host && origin.`protocol`.lowercased() == page.scheme?.lowercased()
    }

    /// A line in the page's console, so a developer looking at why their
    /// button did nothing finds the answer there.
    private func warnOfBlockedDownload(in webView: WKWebView) {
        let message = "Luna blocked a download that a frame of another site started without a click."
        webView.evaluateJavaScript("console.warn(\(Self.jsonString(message)))", completionHandler: nil)
    }

    private nonisolated static func jsonString(_ text: String) -> String {
        (try? String(data: JSONEncoder().encode(text), encoding: .utf8)) ?? "\"\""
    }

    public func webView(
        _ webView: WKWebView,
        navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        delegate?.tabController(self, didStartDownload: download)
    }

    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        resetPerDocumentState()
        commitArrivingPDF()
        // A new document starts unmuted however the tab is set: `muted` is a property of
        // the media elements, and these are new ones. Re-asserted here rather than at
        // `didFinish` because the audio of an autoplaying page starts long before the
        // load settles (§3.4a).
        reapplyMute()
        applySiteZoom()
        publishState()
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        forgetArrivingPDF()
        publishState()
        // Cheap, and it is the only copy §19.3 can recover from once the process dies.
        savedInteractionState = webView.interactionState as? Data
        fallbackURL = webView.url.flatMap { Self.isBlank($0) ? nil : $0 } ?? fallbackURL
        refreshFavicon()
        startMarkdownPage()
        probeForArticle()
    }

    /// §14.8's redirect flag starts clean here, and only here.
    ///
    /// The two obvious alternatives are both wrong:
    ///
    ///  · `didCommit` runs after the redirect callback, so clearing there
    ///    would erase the very thing the flag recorded.
    ///  · `decidePolicyFor` runs again for every redirect target — that is
    ///    how a redirect chain is observable at all — so clearing there would
    ///    erase the flag on the hop that set it.
    ///
    /// `didStartProvisionalNavigation` fires once per navigation, before any
    /// redirect in that navigation, which is exactly the boundary wanted.
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        passwords.sawServerRedirect = false
        // Before the response: a reload reads the file then, and must read this.
        saveEdits()
        publishState()
    }

    public func webView(
        _ webView: WKWebView,
        didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!
    ) {
        // §14.8: "treat a fill into a page reached via a redirect chain as
        // suspicious". Noted, not blocked — a great many real logins redirect
        // through an identity provider, so refusing here would break more
        // sign-ins than it protected. The flag rides along on the offer and the
        // popover says where the password is about to go, which is the one
        // judgement the user can make and Luna cannot.
        passwords.sawServerRedirect = true
        publishState()
    }

    /// §4.5: nothing committed, so WebKit is about to show its own grey default
    /// page. Ours goes there instead.
    public func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        forgetArrivingPDF()
        guard !fellBackFromUpgrade(error), reportNavigationFailure(error) else { return }
        presentErrorPage(for: error, in: webView)
    }

    /// A failure after `didCommit` leaves a partly-rendered page on screen.
    /// Replacing it with an error page would throw away content the user can
    /// already read, so this one only reports.
    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        forgetArrivingPDF()
        _ = reportNavigationFailure(error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recoverFromDeadProcess()
    }

    /// §4.4's two rules in one place: only Luna may navigate to a `luna://` URL,
    /// and an action URL is performed rather than loaded.
    ///
    /// The trust signal is the source document's scheme, because that is the
    /// one thing web content cannot forge — a link, a form, an iframe and a
    /// `location.href` on `https://evil.example` all report `https` here, while
    /// Luna's own loads either carry the one-shot token or come from another
    /// internal page.
    private func decideInternalPage(
        _ url: URL,
        _ navigationAction: WKNavigationAction
    ) -> WKNavigationActionPolicy {
        let sourceScheme = navigationAction.sourceFrame.request.url?.scheme
        guard allowsInternalNavigation(to: url, fromDocumentScheme: sourceScheme) else { return .cancel }
        guard case let .action(action) = InternalPages.route(url) else { return .allow }
        // Not a document: cancel the navigation and do the thing it stands for.
        perform(action)
        return .cancel
    }

    /// Replaces WebKit's default failure page with §4.5's (§4.4 for the route).
    ///
    /// The failing URL comes from the error rather than from `webView.url`:
    /// nothing committed, so the web view still reports the previous page — or
    /// nothing at all for a tab's first load.
    private func presentErrorPage(for error: Error, in webView: WKWebView) {
        let nsError = error as NSError
        let failing = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? fallbackURL
        // An internal page cannot fail — the handler answers every task — so a
        // `luna://` failure here is something else, and routing to another
        // internal page would be a loop with no exit.
        guard failing?.scheme?.lowercased() != InternalPages.scheme else { return }
        // §17.6: an https failure Luna is itself the reason for. The interstitial
        // offers the http original rather than a retry that would fail identically.
        if let failing, let origin = ContentBlocker.shared.downgradeOrigin(for: failing) {
            showErrorPage(.httpsDowngrade, for: origin)
            return
        }
        let kind = InternalPageError.kind(for: error)
        // Only where our own copy is vague: repeating "you're offline" in
        // smaller type underneath "You're offline" is noise.
        let detail = (kind == .generic || kind == .tls) ? nsError.localizedDescription : nil
        showErrorPage(kind, for: failing, detail: detail)
    }

    /// - Returns: whether this was a real failure, rather than one of the two
    ///   that mean "WebKit handed the navigation somewhere else".
    @discardableResult
    private func reportNavigationFailure(_ error: Error) -> Bool {
        publishState()
        // `.cancelled` is what a policy decision of `.cancel` and every download handoff
        // look like from here. Surfacing it would put an error page over a working
        // download.
        let nsError = error as NSError
        guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) else { return false }
        // "Frame load interrupted": what a `.download` policy decision looks like from
        // here. Modern `WKError` has no case for it — the constant only exists as the
        // deprecated `WebKitErrorFrameLoadInterruptedByPolicyChange = 102` in legacy
        // `WebKitErrors.h`, so it is matched by domain and code rather than by importing
        // a symbol that warns.
        guard !(nsError.domain == "WebKitErrorDomain" && nsError.code == 102) else { return false }
        delegate?.tabController(self, didFailWith: error)
        return true
    }
}

// MARK: - WKUIDelegate (§4.2)

extension TabController: WKUIDelegate {

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // §17 decides first. Past it, the URL may still be nil — `window.open()`
        // with no argument, which the page writes into afterwards — and the tab is
        // created regardless: returning nil there is what makes `window.open`
        // look broken.
        guard allowsPopup(navigationAction) else { return nil }
        let child = delegate?.tabController(self, wantsNewTabFor: navigationAction.request.url, configuration: configuration)
        placeOnProbation(child)
        return child
    }

    /// WebKit's window-frame question, the source of `window.outerWidth`,
    /// `outerHeight`, `screenX` and `screenY`. Unanswered, they read 0, a
    /// headless browser's signature, and Hetzner's bot check reloaded until it
    /// put the session on hold. Private delegate SPI under D10's exception
    /// (docs/DECISIONS.md); a WebKit that stops asking leaves them at 0 again.
    /// A tab in no window answers with its own size: wider than 0, and never
    /// narrower than `innerWidth`.
    @objc(_webView:getWindowFrameWithCompletionHandler:)
    public func webView(_ webView: WKWebView, getWindowFrameWithCompletionHandler completion: @escaping (CGRect) -> Void) {
        completion(webView.window?.frame ?? CGRect(origin: .zero, size: webView.bounds.size))
    }

    /// `window.close()`, which WebKit allows only a window a script opened or
    /// one with nothing to go back to, as Safari does. Left unanswered, a
    /// sign-in pop-up stayed as a tab after it had signed the opener in.
    public func webViewDidClose(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        delegate?.tabControllerWantsToClose(self)
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        guard let delegate else { completionHandler(); return }
        Task { await delegate.tabController(self, runJavaScriptAlert: message); completionHandler() }
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        guard let delegate else { completionHandler(false); return }
        Task { completionHandler(await delegate.tabController(self, runJavaScriptConfirm: message)) }
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        guard let delegate else { completionHandler(nil); return }
        Task {
            completionHandler(
                await delegate.tabController(self, runJavaScriptPrompt: prompt, defaultText: defaultText)
            )
        }
    }

    /// On macOS a web view whose delegate leaves this out treats every
    /// `<input type=file>` as cancelled, so the page's Browse button does nothing.
    public func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
    ) {
        guard let delegate else { completionHandler(nil); return }
        Task {
            completionHandler(await delegate.tabController(
                self, chooseFilesAllowingMultiple: parameters.allowsMultipleSelection,
                directories: parameters.allowsDirectories
            ))
        }
    }

    public func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        // §18.8: this path is why the private `mediaDevicesEnabled` preference is never
        // set — it works without it, and setting it crashes the WebContent process.
        Task { decisionHandler(await decide(DeviceRequest.permissions(for: type), host: origin.host)) }
    }

    /// §17.8's location. WebKit asks here from macOS 27; before that it has no public
    /// question to put, and a page's request is refused.
    @available(macOS 27.0, *)
    public func webView(
        _ webView: WKWebView,
        requestGeolocationPermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        Task { decisionHandler(await decide([.location], host: origin.host)) }
    }
}
