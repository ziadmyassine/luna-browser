//
//  DownloadManager.swift
//  Luna
//
//  §15.1/§15.3/§15.4 — the `WKDownloadDelegate` plumbing, the
//  quarantine record, and the confirmation for files that run when you open
//  them. Wave 1 already decided whether something is a download
//  (`NavigationPolicy.shouldDownload`, which is also where §15.4's
//  background-frame rule lives); this file owns everything after that point.
//
//  THREE THINGS THAT ARE NOT OBVIOUS AND COST A DAY EACH:
//
//  1. `WKDownload.delegate` is `weak`. A delegate that is only referenced by
//     the download is deallocated before WebKit asks for a destination, and the
//     download stalls with no error, no callback and nothing in the log. The
//     `tasks` dictionary below is the strong reference that keeps it alive, and
//     the only reason that dictionary exists.
//
//  2. `decideDestinationUsing` takes no `Bool` on macOS 26.5. §15.1
//     records a trap — "must answer `(url, true)`; the second value grants the
//     sandbox extension" — that came from an older SDK. Verified against
//     `MacOSX26.5.sdk/.../WKDownloadDelegate.h`: the protocol's one required
//     method completes with `(NSURL * _Nullable destination)` and nothing else,
//     and the `(URL, Bool)` spelling does not compile. The async form is used
//     here because §15.4's confirmation has to be awaited mid-decision.
//
//  3. There is no byte-count callback. The modern protocol dropped
//     `download(_:didReceive:)`, so `WKDownload.progress` (it is
//     `NSProgressReporting`) is the only progress there is — hence the KVO.
//
//  Everything in this file is `@MainActor` because `WKDownload` and
//  `WKDownloadDelegate` are (`WK_SWIFT_UI_ACTOR` in the SDK). That is what
//  makes it warning-free under strict concurrency with no escape hatches.
//

import AppKit
import BrowserKit
import Foundation
import WebKit

@MainActor
final class DownloadManager {

    /// Newest first — every Space's, because the manager is the app's and a
    /// download does not stop when you switch Space. §15.3's list asks for one
    /// Space's with `items(inSpace:)`.
    private(set) var items: [DownloadItem] = []

    /// What one Space's Downloads list holds (§9.2).
    func items(inSpace spaceID: UUID?) -> [DownloadItem] {
        items.filter { $0.spaceID == spaceID }
    }

    /// Strong references to the per-download delegates. See trap 1.
    private var tasks: [ObjectIdentifier: DownloadTask] = [:]

    /// Where unfinished downloads are kept across a quit or a crash. Nil in
    /// tests that do not need it.
    var persistence: DownloadPersistence?

    /// Any observer re-reads `items` and re-renders. Set by the list panel
    /// while it is open; nil the rest of the time, which is what keeps
    /// progress KVO from costing anything when nothing is watching.
    var onChange: (() -> Void)?

    /// A download landed. The host puts §15.3's list up on whichever
    /// Downloads button its layout is showing, standing on the same button the
    /// file was thrown at (§5.0) and showing the same row finishing.
    ///
    /// The choice is the host's because this file cannot see the chrome, and
    /// the one build where it guessed is the reason the hook exists: it asked
    /// the top bar for an anchor unconditionally, so in the sidebar layout
    /// every completed download put a surface above the window's top-left
    /// corner with its tail pointing into the sidebar toggle. It was answering
    /// the right event at the wrong end of the window.
    var onFinish: ((DownloadItem) -> Void)?

    /// §5.0: the destination is settled and the bytes are on their way, so the
    /// file can be thrown at the Downloads button and the list opened under it.
    ///
    /// Fired here rather than from `begin`, which is where the download
    /// arrives: between the two, §15.4 may have put a confirmation up and the
    /// user may have said no. A file nobody agreed to download must not be
    /// thrown anywhere, and a flight that plays behind a modal sheet is a
    /// flight the user never sees.
    var onBegin: ((DownloadItem) -> Void)?

    /// Luna Control's say over a download from `webView`: nil when it is not
    /// from an agent's tab, otherwise whether the user approved it — which
    /// stands in for the risky-file sheet (`ControlService.approveDownload`).
    var agentApproval: ((_ webView: WKWebView?, _ filename: String, _ risky: Bool) async -> Bool?)?

    // MARK: - Entry point

    /// Call from `BrowserSession.onDownload`, i.e. from
    /// `TabControllerDelegate.tabController(_:didStartDownload:)`. The delegate
    /// is set here, before returning, as that contract requires.
    ///
    /// `pageURL` defaults to the originating frame's own URL, so the host does
    /// not have to look up which tab this came from.
    ///
    /// - Parameters:
    ///   - spaceID: the Space the page was in, which is the list the file will
    ///     appear in (§9.2).
    ///   - session: the session the page was in. See `DownloadItem.session`.
    ///   - filename: the name an extension asked for, which the server's does not replace.
    @discardableResult
    func begin(
        _ download: WKDownload,
        pageURL: URL? = nil,
        inSpace spaceID: UUID? = nil,
        session: BrowserSession? = nil,
        filename: String? = nil
    ) -> DownloadItem {
        let suggested = filename ?? download.originalRequest?.url?.lastPathComponent ?? DownloadDestination.fallbackName
        let item = DownloadItem(
            request: download.originalRequest,
            pageURL: pageURL ?? download.originatingFrame.request.url,
            filename: DownloadDestination.sanitize(suggested),
            spaceID: spaceID,
            session: session,
            requestedName: filename
        )
        adopt(download, for: item)
        add(item)
        return item
    }

    /// Puts a row at the head of the list.
    func add(_ item: DownloadItem) {
        items.insert(item, at: 0)
        onChange?()
    }

    /// - Parameter webView: one made only to carry this download, which
    ///   nothing else would keep alive.
    private func adopt(_ download: WKDownload, for item: DownloadItem, webView: WKWebView? = nil) {
        let task = DownloadTask(manager: self, item: item, download: download, webView: webView)
        tasks[ObjectIdentifier(download)] = task
        download.delegate = task
    }

    // MARK: - User actions (§15.3)

    func reveal(_ item: DownloadItem) {
        guard let url = item.destination, item.isOnDisk else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func open(_ item: DownloadItem) {
        guard let url = item.destination, item.isOnDisk else { return }
        NSWorkspace.shared.open(url)
    }

    func remove(_ item: DownloadItem) {
        items.removeAll { $0 === item }
        forgetPartial(of: item)
        onChange?()
    }

    /// A row that goes before its file was whole takes its bytes with it, or
    /// they sit in the Downloads folder as a `.lunadownload` nobody can open.
    private func forgetPartial(of item: DownloadItem) {
        guard item.state != .inProgress, item.state != .finished else { return }
        persistence?.delete(item)
        if let partial = item.partialURL { try? FileManager.default.removeItem(at: partial) }
    }

    /// §5.6: a private window's rows go when it does, and a file still coming
    /// in is stopped rather than left landing for a window that is not there.
    /// What already reached `~/Downloads` stays; it is the user's file.
    func forget(_ session: BrowserSession) {
        for task in tasks.values where task.item.session === session {
            task.download.cancel()
        }
        items.removeAll { $0.session === session }
        onChange?()
    }

    /// Clears finished and failed entries in one Space. A live download is not
    /// history, and neither is another Space's list: the button is under the
    /// rows it clears.
    func clearCompleted(inSpace spaceID: UUID?) {
        let cleared = items.filter { $0.state != .inProgress && $0.spaceID == spaceID }
        items.removeAll { item in cleared.contains { $0 === item } }
        cleared.forEach(forgetPartial(of:))
        onChange?()
    }

    /// Resume where the bytes stopped when the server allows it, otherwise
    /// re-issue the original request (§15.1a).
    func retry(_ item: DownloadItem) {
        guard item.canRetry, let webView = resumingWebView(for: item) else { return }
        let resumeData = resumableData(for: item)
        if resumeData == nil {
            guard item.request != nil else { return }
            // Starting again writes a new file, so the old bytes go.
            if let partial = item.partialURL { try? FileManager.default.removeItem(at: partial) }
            item.discardResumeData()
        }
        item.restart()
        onChange?()
        let carrier = webView.window == nil ? webView : nil
        Task { @MainActor in
            let download: WKDownload? = if let resumeData {
                await webView.resumeDownload(fromResumeData: resumeData)
            } else if let request = item.request {
                await webView.startDownload(using: request)
            } else {
                nil
            }
            guard let download else { return }
            self.adopt(download, for: item, webView: carrier)
            if resumeData != nil {
                self.tasks[ObjectIdentifier(download)]?.resumed()
                self.persistence?.save(item)
                self.onChange?()
            }
        }
    }

    /// Every paused row, from the toast at launch.
    func resumeAll() {
        for item in items where item.state == .paused { retry(item) }
    }

    /// A web view whose cookies are those of the item's Space: one of its live
    /// tabs, or one made off screen when the Space has none open. Spaces keep
    /// separate jars, so the active tab's would send another account's
    /// cookies. Nil once the item's session has gone.
    func resumingWebView(for item: DownloadItem) -> WKWebView? {
        guard let session = item.session else { return nil }
        guard let spaceID = item.spaceID else {
            return session.activeTabID.flatMap { session.controller(for: $0)?.webView }
        }
        let live = session.controllers.values.first { controller in
            controller.webView != nil && session.tab(controller.id)?.spaceID == spaceID
        }
        if let webView = live?.webView { return webView }
        return WebViewFactory.makeWebView(dataStore: session.dataStore(forSpace: spaceID))
    }

    /// The item's resume data pointed at its partial file, or nil when the
    /// download has to start again: no data, no strong validator, the bytes
    /// are gone, or the record no longer reads.
    private func resumableData(for item: DownloadItem) -> Data? {
        guard let data = item.resumeData,
              ResumePolicy.decide(etag: item.etag, lastModified: item.lastModified) == .resume
        else { return nil }
        guard let partial = item.partialURL else { return data }
        guard FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)),
              var resume = try? DownloadResumeData(data)
        else { return nil }
        resume.point(at: partial)
        return try? resume.data()
    }

    // MARK: - Quit and launch

    /// Stops every live download keeping WebKit's resume data, and writes
    /// it down, so the next launch can pick them up. For quitting only:
    /// WebKit makes resume data on a cancel and nowhere else.
    ///
    /// Time-boxed, because a quit that waits on the network process is a
    /// quit that hangs. A download that has not answered by then is left to
    /// WebKit and comes back as stopped, which Retry starts again.
    func flush(timeout: Duration = .seconds(2)) async {
        let live = tasks.values.filter { !$0.item.isPrivate && $0.item.destination != nil }
        for task in live {
            task.pause { [weak self] resumeData in self?.paused(task, resumeData: resumeData) }
        }
        // `paused` takes each out of `tasks` as WebKit answers.
        let deadline = ContinuousClock.now + timeout
        while live.contains(where: { tasks[ObjectIdentifier($0.download)] != nil }), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        await persistence?.drain()
    }

    private func paused(_ task: DownloadTask, resumeData: Data?) {
        tasks[ObjectIdentifier(task.download)] = nil
        let item = task.item
        let usable = ResumePolicy.decide(etag: item.etag, lastModified: item.lastModified) == .resume
        item.pause(resumeData: usable ? resumeData : nil)
        persistence?.save(item)
        onChange?()
    }

    /// The rows the last run left, put back in the list. Paused ones wait for
    /// Resume; the rest say they stopped.
    @discardableResult
    func restore(into session: BrowserSession) async -> [DownloadItem] {
        guard let persistence else { return [] }
        let known = Set(items.map(\.id))
        let restored = await persistence.records()
            .filter { !known.contains($0.id) }
            .map { DownloadItem(record: $0, session: session) }
        items.append(contentsOf: restored)
        onChange?()
        return restored
    }

    // MARK: - Called back by `DownloadTask`

    /// WebKit reports progress per chunk received, which on a fast
    /// connection is hundreds of times a second. Passed straight on, every
    /// report re-read every row and restarted the bar's travel before it
    /// arrived, and with two files going the main thread spent its frames on
    /// the list: the flight of the next file stuttered and its click waited.
    /// So reports are gathered into one refresh per `loadLineAdvance`, the
    /// time the bar takes to reach a value, which lets each travel finish.
    fileprivate func progressChanged() {
        guard onChange != nil, !isRefreshPending else { return }
        isRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.loadLineAdvance.duration) { [weak self] in
            guard let self else { return }
            isRefreshPending = false
            onChange?()
        }
    }

    private var isRefreshPending = false

    /// The destination is decided and the first byte is on its way. See
    /// `onBegin` for why this is not `begin`.
    fileprivate func started(_ item: DownloadItem) {
        persistence?.save(item)
        onChange?()
        onBegin?(item)
    }

    fileprivate func finished(_ item: DownloadItem, download: WKDownload) {
        tasks[ObjectIdentifier(download)] = nil
        if let partial = item.partialURL, let destination = item.destination {
            item.finish(at: Self.moveIntoPlace(partial, to: destination))
        } else {
            item.finish()
        }
        Self.quarantine(item)
        persistence?.delete(item)
        onChange?()
        // §5: completion is the only thing that gets an announcement of its
        // own — a failure belongs in the list, not over the window. A list
        // already standing open on the button is already showing this row
        // finish, and `onFinish`'s host does nothing in that case.
        onFinish?(item)
    }

    fileprivate func cancelled(_ task: DownloadTask, resumeData: Data?) {
        guard tasks.removeValue(forKey: ObjectIdentifier(task.download)) != nil else { return }
        task.item.fail(CocoaError(.userCancelled), resumeData: resumeData)
        persistence?.save(task.item)
        onChange?()
    }

    fileprivate func failed(_ item: DownloadItem, download: WKDownload, error: any Error, resumeData: Data?) {
        // A download `flush` paused has already been dealt with.
        guard tasks.removeValue(forKey: ObjectIdentifier(download)) != nil else { return }
        if Self.wasHandedOff(item, error: error) {
            remove(item)
            return
        }
        item.fail(error, resumeData: resumeData)
        persistence?.save(item)
        onChange?()
    }

    /// The partial file renamed to the real one, under file coordination so
    /// Finder and anything watching the folder see one move. A name taken
    /// while the download ran gets Finder's next number. Should the move
    /// fail, the file stays where it is rather than being lost.
    private static func moveIntoPlace(_ partial: URL, to destination: URL) -> URL {
        let manager = FileManager.default
        let target = DownloadDestination.unique(destination) { manager.fileExists(atPath: $0.path(percentEncoded: false)) }
        var landed = partial
        var error: NSError?
        NSFileCoordinator().coordinate(
            writingItemAt: partial,
            options: .forMoving,
            writingItemAt: target,
            options: .forReplacing,
            error: &error
        ) { from, to in
            if (try? manager.moveItem(at: from, to: to)) != nil { landed = to }
        }
        return landed
    }

    /// A download cancelled before it had a file, which is not a failure:
    /// WebKit handing a download link that redirects to another site over to
    /// the page, whose file then arrives as a download of its own, or a
    /// destination refused at §15.4's warning or an agent's card. A red row
    /// beside the file that did arrive read as the download failing.
    static func wasHandedOff(_ item: DownloadItem, error: any Error) -> Bool {
        let error = error as NSError
        return item.destination == nil && error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
    }

    // MARK: - §15.3 quarantine

    /// Writes the `com.apple.quarantine` record so Gatekeeper still protects the
    /// user.
    ///
    /// Luna is not sandboxed (§22.1, D8) — the App Sandbox is what
    /// normally has the OS stamp downloads for you. Without this, a `.dmg`
    /// Luna downloads opens with no "downloaded from the internet" check at
    /// all, which is a security regression against every other browser.
    ///
    /// Written through `URLResourceValues.quarantineProperties` rather than a
    /// hand-formatted `setxattr`: the xattr's payload is
    /// `flags;hex-time;agent;uuid` and getting a field wrong produces a record
    /// LaunchServices ignores — silently, which is the worst possible failure
    /// for a security control.
    private static func quarantine(_ item: DownloadItem) {
        guard var url = item.destination else { return }
        var values = URLResourceValues()
        values.quarantineProperties = quarantineProperties(for: item)
        try? url.setResourceValues(values)
    }

    /// `kLSQuarantineOriginURLKey` is what puts the originating page into the
    /// Gatekeeper dialog. A §5.6 download keeps the flag, which is Gatekeeper's
    /// check, and leaves both URLs out: the xattr outlives the window, and a
    /// private window must not leave a record of where it went.
    static func quarantineProperties(for item: DownloadItem) -> [String: Any] {
        var properties: [String: Any] = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineAgentNameKey as String: Bundle.main.bundleIdentifier ?? "Luna",
            kLSQuarantineTimeStampKey as String: Date() as NSDate
        ]
        guard !item.isPrivate else { return properties }
        if let page = item.pageURL { properties[kLSQuarantineOriginURLKey as String] = page as NSURL }
        if let source = item.request?.url { properties[kLSQuarantineDataURLKey as String] = source as NSURL }
        return properties
    }
}

// MARK: - The delegate WebKit talks to

/// One per download, retained by `DownloadManager.tasks`. See trap 1.
@MainActor
private final class DownloadTask: NSObject, WKDownloadDelegate {

    private unowned let manager: DownloadManager
    let item: DownloadItem
    let download: WKDownload
    /// See `DownloadManager.adopt`.
    private let webView: WKWebView?
    private var progressObservation: NSKeyValueObservation?
    /// The bar Finder and the Dock draw while the bytes arrive.
    private var filePublisher: FileProgressPublisher?

    init(manager: DownloadManager, item: DownloadItem, download: WKDownload, webView: WKWebView?) {
        self.manager = manager
        self.item = item
        self.download = download
        self.webView = webView
        super.init()
    }

    /// Picked up from resume data, which goes on writing where it wrote before.
    func resumed() {
        item.resumed(progress: download.progress)
        observeProgress(download.progress)
    }

    /// Finder's or the Dock's cancel. WebKit answers `cancel` through its
    /// completion handler and does not call `didFailWithError` (measured on
    /// macOS 26.5), so the row is told here. The resume data is kept for Retry.
    func cancel() {
        stopObserving()
        download.cancel { [weak self] resumeData in
            guard let self else { return }
            manager.cancelled(self, resumeData: resumeData)
        }
    }

    /// Cancels keeping the resume data, for a quit.
    func pause(_ done: @escaping @MainActor (Data?) -> Void) {
        stopObserving()
        download.cancel { resumeData in done(resumeData) }
    }

    // MARK: Destination

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let name = DownloadDestination.sanitize(
            item.requestedName ?? (suggestedFilename.isEmpty ? item.filename : suggestedFilename)
        )

        // §15.4 — ask before writing anything that runs when it is opened.
        // Awaited here on purpose: WebKit holds the download until we answer,
        // so a declined warning cancels it before a byte hits the disk.
        let risky = DownloadRisk.isRisky(filename: name)
        if let approved = await manager.agentApproval?(download.webView, name, risky) {
            guard approved else { return nil }
        } else if risky, await !confirmRisky(name) {
            return nil
        }

        let window = download.webView?.window
        guard let destination = await DownloadDestination.decide(name, ask: { name, folder in
            await Self.askWhereToSave(name, in: folder, window: window)
        }) else { return nil }
        let partial = DownloadDestination.partial(for: destination)
        item.willWrite(to: destination, partial: partial, progress: download.progress, response: response)
        observeProgress(download.progress)
        manager.started(item)
        return partial
    }

    private func confirmRisky(_ name: String) async -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Download “\(name)”?")
        alert.informativeText = String(
            localized: "This file can run programs on your Mac. Only open it if you trust where it came from."
        )
        alert.addButton(withTitle: String(localized: "Download"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        // Escape must map to Cancel, and the destructive answer must not be the
        // one a stray Return press picks.
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
        }
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A sheet on the window the download came from, so it reads as that
    /// page's question; app-modal only when there is no such window.
    private static func askWhereToSave(_ name: String, in folder: URL, window: NSWindow?) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.directoryURL = folder
        panel.canCreateDirectories = true
        let response = if let window {
            await panel.beginSheetModal(for: window)
        } else {
            panel.runModal()
        }
        return response == .OK ? panel.url : nil
    }

    // MARK: Progress (trap 3)

    private func observeProgress(_ progress: Progress) {
        publish(progress)
        // WebKit updates `Progress` on the main thread; `assumeIsolated` states
        // that rather than hiding it behind an unchecked conformance — same
        // pattern as `TabController.attach`.
        progressObservation = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.manager.progressChanged() }
        }
    }

    private func publish(_ progress: Progress) {
        filePublisher?.unpublish()
        filePublisher = item.partialURL.map { partial in
            FileProgressPublisher(mirroring: progress, fileURL: partial, icon: item.icon) { [weak self] in
                self?.cancel()
            }
        }
    }

    private func stopObserving() {
        progressObservation?.invalidate()
        progressObservation = nil
        filePublisher?.unpublish()
        filePublisher = nil
    }

    // MARK: Completion

    func downloadDidFinish(_ download: WKDownload) {
        stopObserving()
        manager.finished(item, download: download)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        stopObserving()
        manager.failed(item, download: download, error: error, resumeData: resumeData)
    }

    // MARK: Redirects and auth

    func download(
        _ download: WKDownload,
        decidedPolicyForHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> WKDownload.RedirectPolicy {
        .allow
    }

    /// Without this the default is `rejectProtectionSpace`, which breaks every
    /// download behind basic auth or a client certificate.
    func download(
        _ download: WKDownload,
        respondTo challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        (.performDefaultHandling, nil)
    }
}
