//
//  BrowserSession+Lifecycle.swift
//  Luna
//
//  §19.2 hibernation, §6.3 auto-archive and §6.8 snapshots — the half of the
//  lifecycle that needs the session, a web view or AppKit. The decisions
//  themselves are in `BrowserKit/Engine/Lifecycle`, as pure functions over
//  values, so this file is only side effects and timing.
//
//  Timing is the part that is easy to get wrong:
//
//  · Snapshot before hibernate, never after. `takeSnapshot` talks to the
//    WebContent process; once that is gone the archive row loses its picture
//    for good. So the sweep captures first and tears down in the completion —
//    except under critical memory pressure, where holding a renderer alive for
//    a thumbnail is the wrong trade.
//  · Never break §6.2. Nothing here reads `interactionState` late:
//    `BrowserSession+Engine` caches the blob at every settled load, and
//    `cacheSession(of:)` after `hibernate()` only moves the copy the controller
//    already holds. A dead WebContent process reads back nil, which is fine.
//  · Energy (§19.6). One 60 s timer with 30 s tolerance, so it coalesces with
//    whatever else the system is doing rather than pinning a wake-up. Nothing
//    calls `beginActivity`, so App Nap still applies, and Luna terminates when
//    its last window closes.
//
//  Install with one line where the session is built:
//
//      TabLifecycle.install(in: session)
//

import AppKit
import BrowserKit
import UniformTypeIdentifiers
import WebKit

extension BrowserSession {

    /// §19.2 / §6.3 / §6.8, running. Idempotent.
    ///
    /// Also the launch sweep for orphaned `WKWebsiteDataStore`s — one call, one
    /// place the app already calls, and the drain for the deferred store-removal
    /// queue. It lives in `BrowserSession+Spaces.swift`, with the rest of the
    /// profile lifecycle.
    func installLifecycle() {
        TabLifecycle.install(in: self)
        WebViewFactory.keepsSpare = true
        sweepOrphanedProfileStores()
        clearUnreadFromBeforeTheRule()
    }

    /// `chrome.tabs.discard`: as the sweep puts a tab to sleep, except a tab
    /// holding unsaved input, which it would lose.
    func discardForExtension(_ id: UUID) {
        guard !TabLifecycle.hasUnsavedInput(id, in: self) else { return }
        discardController(id)
    }

    /// Keeps the tab awake, for good or until a time, or (nil) lets §19.2
    /// have it again. Not on the undo stack, and never wakes a tab that is
    /// asleep: it applies from the next time the tab is opened. Its sleep
    /// time, for showing beside it: `TabLifecycle.expectedSleep(of:in:)`.
    func setKeepAwake(_ keepAwake: KeepAwake?, tab id: UUID) {
        TabLifecycle.forgetSleptForMemory(id, in: self)
        guard var tab = list.tab(id), tab.keepAwake != keepAwake else { return }
        tab.keepAwake = keepAwake
        write(tab)
        notifyChange()
    }
}

/// The lifecycle pass. One per session.
@MainActor
final class TabLifecycle {

    /// The installed passes, keyed by session.
    ///
    /// A registry rather than a property because a `BrowserSession` extension
    /// cannot add stored state, and the alternative — handing the object back
    /// for `AppDelegate` to retain — makes the integration two lines and a
    /// property in a file this agent does not own. Entries are dropped by
    /// `uninstall(from:)`; the app has one session, for the lifetime of the app.
    private static var installed: [ObjectIdentifier: TabLifecycle] = [:]

    /// §19.2's budget on demand — what `BrowserSession.enforceLiveTabBudget`
    /// calls when a new web view is created. A no-op until the pass is
    /// installed, which `AppDelegate` does before the first tab exists.
    static func enforceBudget(in session: BrowserSession) {
        installed[ObjectIdentifier(session)]?.sweep(pressure: .normal)
    }

    /// The tab's last §6.8 snapshot, for the `⌃⇥` switcher. Nil before the
    /// pass is installed, and for a tab never captured.
    static func snapshot(of id: UUID, in session: BrowserSession) async -> NSImage? {
        await installed[ObjectIdentifier(session)]?.snapshot(for: id)
    }

    /// Whether the tab holds form input that putting it to sleep would lose.
    static func hasUnsavedInput(_ id: UUID, in session: BrowserSession) -> Bool {
        installed[ObjectIdentifier(session)]?.hasUnsavedInput(id) ?? false
    }

    /// What the memory-pressure source calls with each event: picks the
    /// profile the ordinary sweep runs from now on, and on a warning or a
    /// critical event sweeps at once. Called directly by tests.
    /// The rest of the app's answer to a warning or a critical event: a line
    /// in the memory log, and extension backgrounds sent away
    /// (`ExtensionManager.relieve`). A variable so a test can listen.
    static var relievePressure: @MainActor (MemoryPressure, BrowserSession) -> Void = { level, session in
        MemoryTelemetry.shared.logNow(reason: level == .critical ? "pressure critical" : "pressure warning")
        Task { [extensions = session.extensions] in await extensions?.relieve(level) }
    }

    static func memoryPressureChanged(_ pressure: MemoryPressure, in session: BrowserSession) {
        installed[ObjectIdentifier(session)]?.pressureChanged(pressure)
    }

    /// When the tab will go to sleep if nothing changes, for the sidebar to
    /// show: nil for a cold tab, and for one that will not
    /// (`HibernationPolicy.expectedSleep`). Nil before the pass is installed.
    static func expectedSleep(of id: UUID, in session: BrowserSession, now: Date = Date()) -> Date? {
        installed[ObjectIdentifier(session)]?.expectedSleep(of: id, now: now)
    }

    static func install(in session: BrowserSession) {
        let key = ObjectIdentifier(session)
        guard installed[key] == nil else { return }
        installed[key] = TabLifecycle(session: session)
    }

    static func uninstall(from session: BrowserSession) {
        let key = ObjectIdentifier(session)
        installed[key]?.tearDown()
        installed[key] = nil
    }

    /// Stops the clock. Explicit rather than a `deinit`, because a `deinit` is
    /// nonisolated and Swift 6 will not let it touch main-actor state — and
    /// reaching for `nonisolated(unsafe)` to get at a `Timer` would be silencing
    /// the checker rather than answering it.
    func tearDown() {
        timer?.invalidate()
        timer = nil
        pressureSource?.cancel()
        pressureSource = nil
        observation = nil
    }

    private weak var session: BrowserSession?
    /// The last pressure event's level, which picks the profile.
    private var pressure = MemoryPressure.normal
    private var policy: HibernationPolicy { .profile(after: pressure) }
    private let snapshots: SnapshotStore
    private var timer: Timer?
    private var pressureSource: (any DispatchSourceMemoryPressure)?
    private var observation: ObservationToken?

    /// Tabs whose page reported typed-but-unsubmitted input (§19.2).
    private var dirtyTabIDs: Set<UUID> = []
    /// Kept-awake tabs a critical sweep put to sleep, so the Keep Awake menu
    /// can say why. Dropped when the tab wakes or its keep-awake changes.
    private var sleptForMemory: Set<UUID> = []
    /// Web views already carrying the form-watch script, so it is installed once.
    private var instrumented: Set<ObjectIdentifier> = []
    /// Which tab the last snapshot-on-blur was taken against.
    private var lastActiveID: UUID?
    /// When each tab was last left, which is where its idleness starts.
    private var leftAt: [UUID: Date] = [:]
    private var lastPurge = Date.distantPast

    static let formMessageName = "lunaForm"
    /// §6.8 — "downsampled". A sidebar hover preview is ~200 pt wide; 320 gives
    /// it a retina source and keeps a PNG in the tens of kilobytes.
    static let snapshotWidth = 320.0

    private init(session: BrowserSession) {
        self.session = session
        snapshots = SnapshotStore(directory: FaviconService.appCachesDirectory.appending(path: "snapshots"))

        observation = session.addChangeObserver { [weak self] in self?.sessionDidChange() }

        // `[weak self]`: the timer retains its block, so a strong capture would
        // be a cycle that outlives the window.
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sweep(pressure: .normal) }
        }
        // §19.6: a timer that insists on an exact fire time is a timer that
        // wakes an idle Mac. This one has no deadline worth defending.
        timer.tolerance = 30
        self.timer = timer

        // §19.2: under pressure, do not wait for the idle threshold. `.normal`
        // is in the mask only to hear that the pressure has passed.
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                let event = source.data
                let level: MemoryPressure = event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal
                self?.pressureChanged(level)
            }
        }
        source.resume()
        pressureSource = source
    }

    // MARK: - The sweep

    private func pressureChanged(_ level: MemoryPressure) {
        pressure = level
        guard level != .normal, let session else { return }
        sweep(pressure: level, skipSnapshots: level == .critical)
        Self.relievePressure(level, session)
    }

    private func expectedSleep(of id: UUID, now: Date) -> Date? {
        guard let session, let tab = liveActivity().first(where: { $0.id == id }) else { return nil }
        return policy.expectedSleep(of: tab, mru: session.recentTabs, visible: session.visibleTabIDs, now: now)
    }

    func sweep(pressure: MemoryPressure, skipSnapshots: Bool = false) {
        guard let session else { return }
        let now = Date()
        if pressure != .normal { WebViewFactory.dropSpare() }

        let live = liveActivity()
        let doomed = policy.tabsToHibernate(
            live: live,
            mru: session.recentTabs,
            visible: session.visibleTabIDs,
            now: now,
            pressure: pressure
        )
        // A tab awake again has woken from whatever put it to sleep.
        sleptForMemory.subtract(live.map(\.id))
        if pressure == .critical {
            sleptForMemory.formUnion(live.filter { doomed.contains($0.id) && $0.keepAwake?.holds(at: now) == true }.map(\.id))
        }
        for id in doomed {
            if skipSnapshots {
                hibernate(id)
            } else {
                captureSnapshot(of: id) { [weak self] in self?.hibernate(id) }
            }
        }

        clearLapsedKeepAwake(now: now)
        archiveIdleTabs(now: now, activity: live)

        // The 30-day purge is not a per-minute job.
        if now.timeIntervalSince(lastPurge) > 60 * 60 {
            lastPurge = now
            purgeExpiredArchive(now: now)
        }
    }

    /// Every tab holding a web view, as §19.2's policy and §6.3's sweep see it.
    private func liveActivity() -> [TabActivity] {
        guard let session else { return [] }
        return session.controllers.compactMap { (id, controller) -> TabActivity? in
            guard controller.webView != nil, let tab = session.tab(id) else { return nil }
            return TabActivity(
                id: id,
                lastActiveAt: max(tab.lastActiveAt, leftAt[id] ?? .distantPast),
                isAudible: controller.state.isPlayingAudio,
                hasUnsavedInput: dirtyTabIDs.contains(id),
                holdsNowPlaying: session.nowPlayingTabID == id,
                keepAwake: tab.keepAwake
            )
        }
    }

    /// For ⌥⌘K, which asks the sweep's question early. Empty before the pass
    /// is installed.
    static func liveActivity(in session: BrowserSession) -> [TabActivity] {
        installed[ObjectIdentifier(session)]?.liveActivity() ?? []
    }

    /// Drops the controller as well as the web view, so a cold tab costs what
    /// it does after a relaunch: its `Tab` row. Everything a wake needs is off
    /// the controller by then — the blob goes to the row in
    /// `discardController`, the mute is `mutedTabIDs`, and `ensureController`
    /// restores both. Reader mode, the Markdown view and the top colour are
    /// lost, as they are across a relaunch.
    private func hibernate(_ id: UUID) {
        // The snapshot's completion can land after the tab was chosen again.
        guard let session, session.activeTabID != id, session.controller(for: id) != nil else { return }
        // `hibernate()` closes media presentations itself — without that a
        // hibernated tab leaves an orphan Picture-in-Picture window (§19.3).
        session.discardController(id)
        dirtyTabIDs.remove(id)
        leftAt[id] = nil
        // A kept tab's row loses its cup; nothing else here changes a row.
        if sleptForMemory.contains(id) { session.notifyChange() }
    }

    // MARK: - §6.8 snapshots

    /// The tab's last snapshot, for the sidebar hover preview and the archive.
    func snapshot(for id: UUID) async -> NSImage? {
        (await snapshots.snapshot(for: id)).flatMap(NSImage.init(data:))
    }

    /// - Parameter then: runs after the snapshot has been handed to the store —
    ///   or immediately if there is nothing to capture. The tear-down goes here,
    ///   because a snapshot taken after the WebContent process dies comes back
    ///   nil (§6.8).
    private func captureSnapshot(of id: UUID, then: (@MainActor () -> Void)? = nil) {
        guard let webView = session?.controller(for: id)?.webView,
              webView.bounds.width > 1, webView.bounds.height > 1
        else {
            then?()
            return
        }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Self.snapshotWidth)
        // A tab that is not the active one has no screen updates coming, and the
        // default (YES) waits for one that never arrives.
        configuration.afterScreenUpdates = false
        let snapshots = snapshots
        Task {
            let image = try? await webView.takeSnapshot(configuration: configuration)
            // Encoded off the main thread: this runs as the next tab starts
            // loading, and WebKit's first navigation callback for it waits on
            // the main thread.
            if let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
               let png = await Self.pngData(cgImage) {
                await snapshots.store(png, for: id)
            }
            then?()
        }
    }

    @concurrent
    private static func pngData(_ image: CGImage) async -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    // MARK: - Selection changes

    private func sessionDidChange() {
        guard let session else { return }
        instrumentLiveWebViews()
        let active = session.activeTabID
        guard active != lastActiveID else { return }
        // §6.8: "on blur". The outgoing tab is still live at this point, which
        // is the only moment its snapshot is cheap and possible.
        if let previous = lastActiveID {
            leftAt[previous] = Date()
            captureSnapshot(of: previous)
        }
        lastActiveID = active
    }

    // MARK: - Unsaved form input

    /// Adds the form watcher to any live web view that does not have it.
    ///
    /// Done from here rather than in `TabController` because the handler and its
    /// state belong to the lifecycle pass, and `TabController` is not this
    /// agent's file. `evaluateJavaScript` covers the document that is already
    /// loaded; the user script covers every one after it.
    private func instrumentLiveWebViews() {
        guard let session else { return }
        var seen: Set<ObjectIdentifier> = []
        for (id, controller) in session.controllers {
            guard let webView = controller.webView else { continue }
            let key = ObjectIdentifier(webView)
            seen.insert(key)
            guard !instrumented.contains(key) else { continue }
            instrumented.insert(key)

            let content = webView.configuration.userContentController
            // Re-registering a name raises `NSInvalidArgumentException`;
            // removing one that is not there is free.
            content.removeScriptMessageHandler(forName: Self.formMessageName)
            content.add(FormRelay(tabID: id, owner: self), name: Self.formMessageName)
            content.addUserScript(WKUserScript(
                source: Self.formScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false
            ))
            // The document that is already open; the user script covers the rest.
            webView.evaluateJavaScript(Self.formScript, completionHandler: nil)
        }
        // A web view that has gone away takes its entry with it.
        instrumented.formIntersection(seen)
    }

    func setDirty(_ dirty: Bool, for id: UUID) {
        if dirty { dirtyTabIDs.insert(id) } else { dirtyTabIDs.remove(id) }
    }

    func hasUnsavedInput(_ id: UUID) -> Bool { dirtyTabIDs.contains(id) }

    /// §19.2's "unsaved form input", and exactly what it detects:
    ///
    /// · an `input` event from an `<input>`, `<textarea>`, `<select>` or a
    ///   `contenteditable` element — i.e. the user typed something that has not
    ///   been submitted. Cleared on `submit`, and by the next document, because
    ///   this script re-runs on every one.
    /// · a `beforeunload` handler assigned to `window.onbeforeunload`. A handler
    ///   registered with `addEventListener` instead is invisible to any page
    ///   script, so a site that guards its draft that way is not detected. There
    ///   is no API that reports it; this is the honest ceiling of the heuristic.
    ///
    /// It does not know whether the input was meaningful, and it never reads the
    /// values — only that the page was touched.
    private static let formScript = """
    (function () {
      var post = function (dirty) {
        var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.lunaForm;
        if (h) { h.postMessage({ dirty: dirty }); }
      };
      var dirty = false;
      document.addEventListener('input', function (event) {
        if (dirty) { return; }
        var target = event.target;
        if (!target) { return; }
        var name = (target.tagName || '').toLowerCase();
        if (name === 'input' || name === 'textarea' || name === 'select' || target.isContentEditable) {
          dirty = true;
          post(true);
        }
      }, true);
      document.addEventListener('submit', function () { dirty = false; post(false); }, true);
      post(typeof window.onbeforeunload === 'function');
    })();
    """
}

// MARK: - Keep awake and §6.3, outside the class body for its length limit

extension TabLifecycle {

    /// The profile the ordinary sweep is running, `relaxed` before the pass
    /// is installed.
    static func policy(in session: BrowserSession) -> HibernationPolicy {
        installed[ObjectIdentifier(session)]?.policy ?? .relaxed
    }

    /// Whether the tab is asleep because critical pressure took it while it
    /// was kept awake, the one case the keep-awake gives way to.
    static func sleptForMemory(_ id: UUID, in session: BrowserSession) -> Bool {
        installed[ObjectIdentifier(session)]?.sleptForMemory.contains(id) == true && session.controller(for: id) == nil
    }

    static func forgetSleptForMemory(_ id: UUID, in session: BrowserSession) {
        installed[ObjectIdentifier(session)]?.sleptForMemory.remove(id)
    }

    /// A timed keep-awake that has run out is cleared, so the row's cup goes
    /// on the next pass rather than on a timer of its own.
    private func clearLapsedKeepAwake(now: Date) {
        guard let session else { return }
        for tab in session.allTabs(includeArchived: false) {
            if let kept = tab.keepAwake, !kept.holds(at: now) { session.setKeepAwake(nil, tab: tab.id) }
        }
    }

    // MARK: - §6.3 auto-archive

    /// One of `AutoArchive.choices`, set in Settings › General and re-read on
    /// every pass.
    static let autoArchiveHoursKey = "luna.autoArchiveHours"

    static var autoArchiveHours: Double {
        UserDefaults.standard.object(forKey: autoArchiveHoursKey) as? Double ?? AutoArchive.defaultHours
    }

    private func archiveIdleTabs(now: Date, activity: [TabActivity]) {
        guard let session else { return }
        let doomed = AutoArchive.idleTabs(
            session.allTabs(includeArchived: false),
            now: now,
            hours: Self.autoArchiveHours,
            excluding: session.visibleTabIDs,
            activity: activity
        )
        guard !doomed.isEmpty else { return }
        // `closeTab` is §6.3's archive — same soft delete as ⌘W, so the row
        // keeps its title, URL and favicon. The undo stack is the user's record
        // of what they did, so a background sweep stays out of it.
        session.undoManager.disableUndoRegistration()
        for id in doomed { session.closeTab(id) }
        session.undoManager.enableUndoRegistration()
    }

    private func purgeExpiredArchive(now: Date) {
        guard let session else { return }
        let expired = AutoArchive.expired(session.archived, now: now)
        guard !expired.isEmpty else { return }
        session.archived.removeAll { expired.contains($0.id) }
        let store = session.store
        let snapshots = snapshots
        Task {
            for id in expired {
                try? await store.delete(tabID: id)
                await snapshots.remove(id)
            }
        }
        session.notifyChange()
    }
}

/// Holds the lifecycle pass weakly: `WKUserContentController` retains its
/// message handlers strongly, so a strong reference here would pin the web view
/// and its WebContent process for as long as the configuration lives — the
/// exact leak `TabController`'s `MediaMessageRelay` header describes.
@MainActor
private final class FormRelay: NSObject, WKScriptMessageHandler {
    private let tabID: UUID
    private weak var owner: TabLifecycle?

    init(tabID: UUID, owner: TabLifecycle) {
        self.tabID = tabID
        self.owner = owner
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == TabLifecycle.formMessageName,
              let body = message.body as? [String: Any],
              let dirty = body["dirty"] as? Bool
        else { return }
        owner?.setDirty(dirty, for: tabID)
    }
}
