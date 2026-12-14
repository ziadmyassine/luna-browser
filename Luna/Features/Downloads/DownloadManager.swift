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

    /// Downloads fetched in slices outside WebKit, by item.
    var segments: [UUID: SegmentedRun] = [:]

    /// Rows that are HLS videos, by item, for as long as the row is there:
    /// Retry starts the same grab again.
    var videos: [UUID: VideoGrab] = [:]

    /// The last finished download's rate, which `SegmentGate` judges the
    /// time a new one has left by.
    var lastBytesPerSecond: Double?

    /// Three at a time; the rest wait here, parked with their resume data.
    var queue = DownloadQueue()

    /// Downloads holding a slot: every live one, including those WebKit has
    /// not yet asked for a destination.
    var running: Int { items.count(where: { $0.state == .inProgress }) }

    /// Downloads WebKit is still carrying.
    var liveTasks: Int { tasks.count }

    /// Set by `flush`, which stops downloads to quit rather than to make room.
    private var isQuitting = false

    /// See `progressChanged`.
    private var isRefreshPending = false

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
        queue.remove(item.id)
        forgetPartial(of: item)
        onChange?()
    }

    /// A row that goes before its file was whole takes its bytes with it, or
    /// they sit in the Downloads folder as a `.lunadownload` nobody can open.
    private func forgetPartial(of item: DownloadItem) {
        videos.removeValue(forKey: item.id)?.discard()
        guard item.state != .inProgress, item.state != .finished else { return }
        persistence?.delete(item)
        if let partial = item.partialURL { SegmentedDownload.remove(partial: partial) }
    }

    /// §5.6: a private window's rows go when it does, and a file still coming
    /// in is stopped rather than left landing for a window that is not there.
    /// What already reached `~/Downloads` stays; it is the user's file, and
    /// the bytes of one that did not finish go, since nothing brings it back.
    func forget(_ session: BrowserSession) {
        for task in tasks.values where task.item.session === session {
            haltDiscarding(task)
        }
        for item in items where item.session === session && item.state != .inProgress { forgetPartial(of: item) }
        for item in items where item.session === session { segments.removeValue(forKey: item.id)?.stop {} }
        for item in items where item.session === session { videos.removeValue(forKey: item.id)?.discard() }
        for item in items where item.session === session { queue.remove(item.id) }
        items.removeAll { $0.session === session }
        onChange?()
    }

    /// Clears finished and failed entries in one Space. A live download is not
    /// history, and neither is another Space's list: the button is under the
    /// rows it clears.
    func clearCompleted(inSpace spaceID: UUID?) {
        let cleared = items.filter { !$0.isLive && $0.spaceID == spaceID }
        items.removeAll { item in cleared.contains { $0 === item } }
        cleared.forEach(forgetPartial(of:))
        onChange?()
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
        guard let data = item.resumeData, item.isResumable else { return nil }
        guard let partial = item.partialURL else { return data }
        guard FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)),
              var resume = try? DownloadResumeData(data)
        else { return nil }
        resume.point(at: partial)
        return try? resume.data()
    }
}

// MARK: - Pause and the queue

extension DownloadManager {

    /// Resume where the bytes stopped when the server allows it, otherwise
    /// re-issue the original request (§15.1a). With every slot taken it
    /// waits its turn instead.
    func retry(_ item: DownloadItem) {
        guard item.canRetry else { return }
        guard queue.hasRoom(running: running) else {
            item.queue(resumeData: item.resumeData)
            queue.park(item.id)
            persistence?.save(item)
            onChange?()
            return
        }
        start(item)
    }

    /// Stops a download keeping its resume data, or takes a waiting one out of
    /// the queue. Resume is `retry`.
    func pause(_ item: DownloadItem) {
        if item.state == .queued {
            queue.remove(item.id)
            item.pause(resumeData: item.resumeData)
            persistence?.save(item)
            onChange?()
            return
        }
        if pauseOutsideWebKit(item) { return }
        guard item.state == .inProgress, item.destination != nil,
              let task = tasks.values.first(where: { $0.item === item })
        else { return }
        halt(task) { [weak self] resumeData in self?.paused(task, resumeData: resumeData) }
    }

    private func start(_ item: DownloadItem) {
        if videos[item.id] != nil { startVideo(item) } else { startInWebKit(item) }
    }

    private func startInWebKit(_ item: DownloadItem) {
        guard let webView = resumingWebView(for: item) else {
            // Its window has gone.
            return stopWaiting(item) { $0.pause(resumeData: $0.resumeData) }
        }
        let resumeData = resumableData(for: item)
        if resumeData == nil, continueSegments(of: item, through: webView) { return }
        if resumeData == nil {
            // Nothing to start from: a POST is not kept, and its bytes are gone.
            guard item.request != nil else { return stopWaiting(item) { $0.fail(.file, resumeData: nil) } }
            // Starting again writes a new file, so the old bytes go.
            if let partial = item.partialURL { SegmentedDownload.remove(partial: partial) }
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

    /// Cancels keeping the resume data. WebKit answers a cancel through its
    /// completion handler and never calls `didFailWithError` (measured on
    /// macOS 26.5), so this is where the task is let go; a bare `cancel()`
    /// left it in `tasks` for good.
    private func halt(_ task: DownloadTask, then done: @escaping @MainActor (Data?) -> Void) {
        task.pause { [weak self] resumeData in
            self?.tasks[ObjectIdentifier(task.download)] = nil
            done(resumeData)
            self?.promote()
        }
    }

    /// A queued item `promote` has already taken out of the queue and cannot
    /// start: left `.queued` it would wait for good, where Retry cannot reach.
    private func stopWaiting(_ item: DownloadItem, _ end: (DownloadItem) -> Void) {
        if item.state == .queued { end(item) }
    }

    /// Stops a download for good, its bytes on disk with it: once WebKit has
    /// let go of the file, or it would go on writing to a deleted one.
    private func haltDiscarding(_ task: DownloadTask) {
        let partial = task.item.partialURL
        halt(task) { _ in
            if let partial { SegmentedDownload.remove(partial: partial) }
        }
    }

    /// Starts the oldest waiting downloads while there is room.
    func promote() {
        guard !isQuitting else { return }
        while queue.hasRoom(running: running), let id = queue.next() {
            guard let item = items.first(where: { $0.id == id && $0.state == .queued }) else { continue }
            start(item)
        }
    }

    /// `url`, or Finder's next number when another download than `item` is
    /// already bound for it. Two files of one name started together are both
    /// resolved before either has written a byte, so the disk cannot tell
    /// them apart, and WebKit cancelled the second. Decided here, on the main
    /// actor and before `willWrite`, so no third can slip between.
    ///
    /// A paused or stopped download keeps its bytes in its `.lunadownload`,
    /// so its name is taken too while they are on disk.
    func claim(_ url: URL, for item: DownloadItem? = nil) -> URL {
        let manager = FileManager.default
        let taken = Set(items.filter { other in
            guard other !== item else { return false }
            if other.isLive { return true }
            return other.partialURL.map { manager.fileExists(atPath: $0.path(percentEncoded: false)) } ?? false
        }.compactMap(\.destination))
        guard taken.contains(url) else { return url }
        return DownloadDestination.unique(url) { candidate in
            taken.contains(candidate)
                || manager.fileExists(atPath: candidate.path(percentEncoded: false))
                || manager.fileExists(atPath: DownloadDestination.partial(for: candidate).path(percentEncoded: false))
        }
    }

    /// Whether a download whose destination was just decided has to wait.
    /// It is one of the running ones already, hence the one taken off.
    func mustWait(_ item: DownloadItem) -> Bool {
        queue.admit(running: running - 1, resumable: item.isResumable) == .park
    }

    /// Stops a download WebKit has just started writing and puts it at the
    /// back of the queue.
    func park(_ task: DownloadTask) {
        halt(task) { [weak self] resumeData in
            guard let self else { return }
            task.item.queue(resumeData: resumeData)
            queue.park(task.item.id)
            persistence?.save(task.item)
            onChange?()
        }
    }
}

// MARK: - Quit and launch

extension DownloadManager {

    /// Stops every live download keeping WebKit's resume data, and writes
    /// it down, so the next launch can pick them up. For quitting only:
    /// WebKit makes resume data on a cancel and nowhere else.
    ///
    /// Time-boxed, because a quit that waits on the network process is a
    /// quit that hangs. A download that has not answered by then is left to
    /// WebKit and comes back as stopped, which Retry starts again.
    func flush(timeout: Duration = .seconds(2)) async {
        isQuitting = true
        let live = tasks.values.filter { !$0.item.isPrivate && $0.item.destination != nil }
        for task in live {
            halt(task) { [weak self] resumeData in self?.paused(task, resumeData: resumeData) }
        }
        // A private download is not kept across the quit, so neither are its bytes.
        let unkept = tasks.values.filter(\.item.isPrivate)
        for task in unkept { haltDiscarding(task) }
        for item in items where item.isPrivate && item.state != .inProgress { forgetPartial(of: item) }
        for item in items where segments[item.id] != nil && !item.isPrivate { pauseSegments(of: item) }
        // Nothing of a grab survives a quit, so its files go now.
        for grab in videos.values { grab.discard() }
        // `paused` takes each out of `tasks` as WebKit answers.
        let deadline = ContinuousClock.now + timeout
        while (live + unkept).contains(where: { tasks[ObjectIdentifier($0.download)] != nil }) || !segments.isEmpty,
              ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        await persistence?.drain()
    }

    private func paused(_ task: DownloadTask, resumeData: Data?) {
        let item = task.item
        item.pause(resumeData: item.isResumable ? resumeData : nil)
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

    /// Lets go of a download WebKit no longer carries for us.
    func release(_ task: DownloadTask) {
        tasks[ObjectIdentifier(task.download)] = nil
    }

    /// WebKit reports progress per chunk received, which on a fast
    /// connection is hundreds of times a second. Passed straight on, every
    /// report re-read every row and restarted the bar's travel before it
    /// arrived, and with two files going the main thread spent its frames on
    /// the list: the flight of the next file stuttered and its click waited.
    /// So reports are gathered into one refresh per `loadLineAdvance`, the
    /// time the bar takes to reach a value, which lets each travel finish.
    func progressChanged() {
        guard onChange != nil, !isRefreshPending else { return }
        isRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.loadLineAdvance.duration) { [weak self] in
            guard let self else { return }
            isRefreshPending = false
            onChange?()
        }
    }

    /// The destination is decided and the first byte is on its way. See
    /// `onBegin` for why this is not `begin`.
    func started(_ item: DownloadItem) {
        persistence?.save(item)
        onChange?()
        onBegin?(item)
    }

    func finished(_ item: DownloadItem, download: WKDownload) {
        tasks[ObjectIdentifier(download)] = nil
        complete(item)
    }

    /// The bytes are all in the partial, whichever path fetched them.
    func complete(_ item: DownloadItem) {
        if let since = item.writingSince, let bytes = item.progress?.completedUnitCount, bytes > 0 {
            lastBytesPerSecond = Double(bytes) / max(Date().timeIntervalSince(since), 0.001)
        }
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
        promote()
    }

    func cancelled(_ task: DownloadTask, resumeData: Data?) {
        guard tasks.removeValue(forKey: ObjectIdentifier(task.download)) != nil else { return }
        task.item.fail(.user, resumeData: resumeData)
        persistence?.save(task.item)
        onChange?()
        promote()
    }

    func failed(_ item: DownloadItem, download: WKDownload, error: any Error, resumeData: Data?) {
        // A download `flush` paused has already been dealt with.
        guard tasks.removeValue(forKey: ObjectIdentifier(download)) != nil else { return }
        defer { promote() }
        // Refused at the destination for its status, and already says why.
        if case .failed = item.state {
            onChange?()
            return
        }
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
