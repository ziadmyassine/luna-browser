import CryptoKit
import Foundation
import WebKit

/// One Space's extensions (§16.1): its `WKWebExtensionController`, the contexts
/// loaded into it, and what they are told about the Space's windows and tabs.
///
/// Every Space has one from the moment its first web view is built, whether or
/// not anything is installed — about 1 MB and no processes (docs/EXTENSIONS.md
/// §3.2). The controller has to be on a web view's configuration before the
/// view exists, so one attached later would mean rebuilding every tab.
@MainActor
public final class ExtensionHost: NSObject {

    public let spaceID: UUID
    public let controller: WKWebExtensionController
    let backgroundStore: WKWebsiteDataStore
    /// The Space's own store: the sites `chrome.browsingData` may clear.
    let dataStore: WKWebsiteDataStore
    /// Where the Space's background pages, popups and options run: the Space's
    /// own store when it shares its sign-ins with extensions, else
    /// `backgroundStore` (docs/EXTENSIONS.md §3.11).
    let pagesStore: WKWebsiteDataStore

    weak var browser: (any ExtensionBrowser)?
    weak var ui: (any ExtensionUI)?
    weak var services: (any ExtensionServices)?
    /// History and closed tabs for the shim's answers.
    var store: BrowserStore?
    /// Where hosts for native messaging are found (docs/EXTENSIONS.md §5).
    var native = ExtensionNative(ownFolder: URL.applicationSupportDirectory.appending(path: "NativeMessagingHosts"))
    let shim = ExtensionShimState()
    /// A runtime prompt was answered; the manager persists the new grants.
    var onGrantsChanged: ((String, ExtensionGrants) -> Void)?
    /// How a background is started; tests count the calls.
    var backgroundStarter: BackgroundStarter = { await ExtensionHost.startBackground($0) }
    /// Which process runs a context's background page; the manager's reader.
    var backgroundPID: (WKWebExtensionContext) -> pid_t? = { ExtensionFootprint.backgroundPID(of: $0) }
    /// The process last seen running each extension's background. WebKit
    /// unloads an idle worker's page every half minute or so but keeps its
    /// process, where a leak lives, and the page is gone at most moments a
    /// timer looks. So it is noted whenever the page is known to be up — a
    /// size check that finds it, and every message the extension sends —
    /// and forgotten when the context is unloaded.
    private(set) var backgroundProcesses: [String: pid_t] = [:]
    /// The clock recovery's backoff reads.
    var now: () -> Date = Date.init

    private(set) var contexts: [String: WKWebExtensionContext] = [:]
    /// Internal only because the delegate is next door and updates grants.
    var loaded: [String: (directory: URL, grants: ExtensionGrants)] = [:]
    private var hasClearedWorkers = false
    /// Recoveries since the extension was last loaded, and when the last was.
    private var recoveries: [String: (count: Int, last: Date)] = [:]
    private var errorObserver: (any NSObjectProtocol)?

    private(set) var snapshot = ExtensionSnapshot()
    private var tabAdapters: [UUID: ExtensionTab] = [:]
    private var windowAdapters: [UUID: ExtensionWindow] = [:]
    private var tabProperties: [UUID: TabProperties] = [:]

    /// The waits before each recovery after the first (§4: a failed worker
    /// stays failed unless the host reloads it). Past the last, the extension
    /// is left as it is until it is loaded again: retrying once a minute for
    /// good kept a broken one churning a process all day.
    static let recoveryBackoff: [TimeInterval] = [60, 5 * 60, 30 * 60]
    /// `loadBackgroundContent` has been seen never to call back (§4, Ora with
    /// Bitwarden); after this long it is treated as failed.
    static let backgroundTimeout: Duration = .seconds(8)

    /// - Parameters:
    ///   - dataStore: the Space's own, identified store. Its identifier names
    ///     the controller's storage, so it has to be the same every launch.
    ///   - sharesSessions: run the extension pages in `dataStore`, so a
    ///     worker's `fetch` with `credentials: "include"` carries the Space's
    ///     cookies, as it does in Chrome. Off, they run in a store of their own.
    init(spaceID: UUID, dataStore: WKWebsiteDataStore, sharesSessions: Bool = false) {
        self.spaceID = spaceID
        self.dataStore = dataStore
        let identifier = dataStore.identifier ?? UUID()
        backgroundStore = WKWebsiteDataStore(forIdentifier: Self.backgroundStoreIdentifier(forSpaceStore: identifier))
        pagesStore = sharesSessions ? dataStore : backgroundStore

        // All of it before `init`: `controller.configuration` hands back a copy.
        let configuration = WKWebExtensionController.Configuration(identifier: identifier)
        configuration.defaultWebsiteDataStore = dataStore
        // Background pages register their workers in this store, not in
        // `defaultWebsiteDataStore`. A store of their own is what lets launch
        // clear stale registrations without touching the sites' workers (§4);
        // a Space that shares its sign-ins gives that up for the cookies.
        let extensionPages = WKWebViewConfiguration()
        extensionPages.websiteDataStore = pagesStore
        extensionPages.applicationNameForUserAgent = WebViewFactory.extensionApplicationNameForUserAgent
        configuration.webViewConfiguration = extensionPages
        controller = WKWebExtensionController(configuration: configuration)
        super.init()
        controller.delegate = self
        errorObserver = NotificationCenter.default.addObserver(
            forName: WKWebExtensionContext.errorsDidUpdateNotification, object: nil, queue: .main
        ) { [weak self] note in
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated { self?.errorsDidUpdate(object as? WKWebExtensionContext) }
        }
    }

    /// Unloads everything and stops watching for failed backgrounds.
    func tearDown() {
        for id in Array(contexts.keys) { unload(id) }
        if let errorObserver { NotificationCenter.default.removeObserver(errorObserver) }
        errorObserver = nil
    }

    /// Deletes what extensions stored under this controller (`storage.local`
    /// and the rest): one extension's, or with nil everyone's.
    func removeStoredData(of id: String?) async {
        let types = WKWebExtensionController.allExtensionDataTypes
        let records = await controller.dataRecords(ofTypes: types).filter { id == nil || $0.uniqueIdentifier == id }
        guard !records.isEmpty else { return }
        await withCheckedContinuation { continuation in
            controller.removeData(ofTypes: types, from: records) { continuation.resume() }
        }
    }

    /// Where a Space's background pages keep their data: a store of their own,
    /// derived from the Space's so it needs no column. `SpaceJarStore` keeps and
    /// removes it alongside the Space's, or the orphan sweep would delete it.
    public nonisolated static func backgroundStoreIdentifier(forSpaceStore identifier: UUID) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("luna.extensions.background".utf8) + withUnsafeBytes(of: identifier.uuid) {
            Data($0)
        }).prefix(16))
        // RFC 9562's version-5 bits, so it reads as the name-based UUID it is.
        bytes[6] = bytes[6] & 0x0F | 0x50
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBufferPointer { NSUUID(uuidBytes: $0.baseAddress) as UUID }
    }

    // MARK: - Contexts

    /// Loads `id` from `directory` with `grants` applied first — WebKit keeps no
    /// grants across launches, so they are always Luna's to re-apply.
    func load(_ id: String, from directory: URL, grants: ExtensionGrants) async throws {
        recoveries[id] = nil
        if !hasClearedWorkers {
            hasClearedWorkers = true
            await clearWorkerRegistrations()
        }
        let context = try await attach(id, from: directory, grants: grants)
        // Only a persistent page is started here. WebKit loads any other
        // background on demand, when an event it listens for fires
        // (WKWebExtensionContext.h, `loadBackgroundContent`); starting each
        // at launch kept every one, and its process, in memory in every Space.
        if context.webExtension.hasPersistentBackgroundContent, await !backgroundStarter(context) {
            await recover(id)
        }
    }

    func unload(_ id: String) {
        guard let context = contexts.removeValue(forKey: id) else { return }
        try? controller.unload(context)
        loaded[id] = nil
        backgroundProcesses[id] = nil
        shim.release(id)
        // Its ports read as gone only once WebKit has had a turn.
        DispatchQueue.main.async { MainActor.assumeIsolated { ExtensionNative.stopOrphans() } }
    }

    /// New grants on a loaded context, replacing the old ones outright so a
    /// revocation takes effect too.
    func apply(_ grants: ExtensionGrants, to id: String) {
        guard let context = contexts[id] else { return }
        grants.apply(to: context)
        context.setPermissionStatus(.grantedExplicitly, for: .nativeMessaging)
        loaded[id]?.grants = grants
    }

    private func attach(_ id: String, from directory: URL, grants: ExtensionGrants) async throws -> WKWebExtensionContext {
        unload(id)
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: directory))
        // Both fixed, or the extension's storage moves every launch (§3.3).
        context.uniqueIdentifier = id
        context.baseURL = URL(string: "webkit-extension://\(id)/")!
        context.isInspectable = WebViewFactory.isWebInspectorEnabled
        grants.apply(to: context)
        // The shim reaches Luna by native messaging, so every extension has
        // it from WebKit, here and in `apply`; an app on this Mac only answers
        // one whose own manifest asked (`asksForNative`).
        context.setPermissionStatus(.grantedExplicitly, for: .nativeMessaging)
        try controller.load(context)
        contexts[id] = context
        loaded[id] = (directory, grants)
        if shim.loadsThisRun.contains(id) { shim.loadedBefore.insert(id) }
        shim.loadsThisRun.insert(id)
        return context
    }

    /// The §4 trap: a service-worker registration left from the last launch
    /// is reused and never started, silently. The store-wide removal is the
    /// only one that works — `dataRecords(ofTypes:)` does not list
    /// `webkit-extension://` origins. It is free when `pagesStore` holds
    /// nothing but extension pages; in a Space that shares its sign-ins it
    /// also unregisters the Space's sites' workers, which register again on
    /// their next visit.
    private func clearWorkerRegistrations() async {
        await pagesStore.removeData(ofTypes: [WKWebsiteDataTypeServiceWorkerRegistrations], modifiedSince: .distantPast)
    }

    /// Unload, clear the registrations, attach again, on `recoveryBackoff`.
    /// A failure inside a wait is left for the next error after it. Only a
    /// persistent page is started; WebKit wakes any other when it is needed.
    func recover(_ id: String) async {
        guard let entry = loaded[id] else { return }
        if let done = recoveries[id] {
            guard done.count <= Self.recoveryBackoff.count else { return }
            guard now().timeIntervalSince(done.last) >= Self.recoveryBackoff[done.count - 1] else { return }
        }
        let count = (recoveries[id]?.count ?? 0) + 1
        recoveries[id] = (count, now())
        if count > Self.recoveryBackoff.count {
            let space = spaceID
            extensionLog.notice("\(id, privacy: .public) recovered for the last time in Space \(space, privacy: .public)")
        }
        unload(id)
        await clearWorkerRegistrations()
        guard let context = try? await attach(id, from: entry.directory, grants: entry.grants) else { return }
        if context.webExtension.hasPersistentBackgroundContent { _ = await backgroundStarter(context) }
    }

    func noteBackgroundProcess(of context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        guard contexts[id] === context, let pid = backgroundPID(context) else { return }
        backgroundProcesses[id] = pid
    }

    /// Unloads and attaches again, which ends its background process. A
    /// persistent page is started again, as at load; any other waits for WebKit.
    /// Returns whether it was cycled.
    ///
    /// Not while a live tab here shows a page the extension put content in.
    /// In pages already open WebKit gives the new context the content world of
    /// the one it replaced and runs its content scripts there again, where
    /// they find what their first run left and stop, while that run's calls
    /// into the extension are never answered, so the extension goes dead in
    /// that tab until it is reloaded.
    @discardableResult
    func cycle(_ id: String) async -> Bool {
        guard let entry = loaded[id] else { return false }
        if let context = contexts[id], hasContentInLiveTab(context) {
            let space = spaceID
            extensionLog.notice("\(id, privacy: .public) left loaded in Space \(space, privacy: .public): it has content in a live tab")
            return false
        }
        do {
            let context = try await attach(id, from: entry.directory, grants: entry.grants)
            if context.webExtension.hasPersistentBackgroundContent { _ = await backgroundStarter(context) }
        } catch {
            let space = spaceID, why = error.localizedDescription
            extensionLog.error("\(id, privacy: .public) did not load again in Space \(space, privacy: .public): \(why, privacy: .public)")
        }
        return true
    }

    /// A hibernated tab does not count: its page loads afresh when it wakes,
    /// and the content scripts with it.
    private func hasContentInLiveTab(_ context: WKWebExtensionContext) -> Bool {
        guard context.hasInjectedContent, let browser else { return false }
        return browser.extensionTabs(inSpace: spaceID).contains { tab in
            guard let url = browser.controller(for: tab.id)?.webView?.url else { return false }
            return context.hasInjectedContent(for: url)
        }
    }

    private func errorsDidUpdate(_ context: WKWebExtensionContext?) {
        guard let context, contexts[context.uniqueIdentifier] === context else { return }
        let failed = context.errors.contains {
            ($0 as NSError).domain == WKWebExtensionContext.errorDomain
                && ($0 as NSError).code == WKWebExtensionContext.Error.backgroundContentFailedToLoad.rawValue
        }
        guard failed else { return }
        Task { await recover(context.uniqueIdentifier) }
    }

    /// True once the background has loaded; false on an error or no answer in time.
    static func startBackground(_ context: WKWebExtensionContext) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            context.loadBackgroundContent { error in
                MainActor.assumeIsolated { once.resume(error == nil) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: backgroundTimeout)
                once.resume(false)
            }
        }
    }

    /// A continuation two callers race to resume.
    @MainActor
    private final class Once {
        private var continuation: CheckedContinuation<Bool, Never>?
        init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }
        func resume(_ value: Bool) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}

// MARK: - Windows and tabs

extension ExtensionHost {

    private struct TabProperties: Equatable {
        var title: String
        var url: URL?
        var isLoading: Bool
    }

    /// Re-reads the Space's windows and tabs and tells WebKit what changed.
    /// Called on every structural change; a change that moved nothing costs
    /// one comparison.
    func sync() {
        guard let browser else { return }
        let windows = browser.extensionWindows(inSpace: spaceID)
        var next = ExtensionSnapshot(windows: windows.ids, focused: windows.focused)
        next.tabs = browser.extensionTabs(inSpace: spaceID).map(\.id)
        next.activeTab = next.primaryWindow.flatMap(browser.activeTabID(inWindow:)).flatMap {
            next.tabs.contains($0) ? $0 : nil
        }
        let events = ExtensionSnapshot.events(from: snapshot, to: next)
        snapshot = next
        for event in events { deliver(event) }
    }

    private func deliver(_ event: ExtensionSnapshot.Event) {
        switch event {
        case .openWindow(let id):
            controller.didOpenWindow(windowAdapter(id))
        case .focusWindow(let id):
            controller.didFocusWindow(id.map(windowAdapter))
        case .closeTab(let id):
            tabProperties[id] = nil
            if let tab = tabAdapters.removeValue(forKey: id) { controller.didCloseTab(tab, windowIsClosing: false) }
        case .closeWindow(let id):
            if let window = windowAdapters.removeValue(forKey: id) { controller.didCloseWindow(window) }
        case .openTab(let id), .moveTab(let id, _, _), .activateTab(let id, _):
            if let tab = tabAdapter(id) { deliver(event, about: tab) }
        }
    }

    private func deliver(_ event: ExtensionSnapshot.Event, about tab: ExtensionTab) {
        switch event {
        case .openTab:
            controller.didOpenTab(tab)
        case let .moveTab(_, from, oldWindow):
            controller.didMoveTab(tab, from: from, in: oldWindow.flatMap { windowAdapters[$0] })
        case let .activateTab(_, previous):
            controller.didActivateTab(tab, previousActiveTab: previous.flatMap { tabAdapters[$0] })
        default:
            break
        }
    }

    /// Title, URL and loading, as the tab reports them. Hibernating changes
    /// none of the three, so it reaches no extension.
    func tabDidChange(_ id: UUID, state: TabState) {
        guard let tab = tabAdapters[id] else { return }
        let now = TabProperties(title: state.title, url: state.url, isLoading: state.isLoading)
        let old = tabProperties.updateValue(now, forKey: id)
        guard let old, old != now else { return }
        var changed: WKWebExtension.TabChangedProperties = []
        if old.title != now.title { changed.insert(.title) }
        if old.url != now.url { changed.insert(.URL) }
        if old.isLoading != now.isLoading { changed.insert(.loading) }
        controller.didChangeTabProperties(changed, for: tab)
    }

    /// The adapter for a tab the Space shows, made on first use and kept until it closes.
    func tabAdapter(_ id: UUID) -> ExtensionTab? {
        if let existing = tabAdapters[id] { return existing }
        guard snapshot.tabs.contains(id) else { return nil }
        let tab = ExtensionTab(id: id, host: self)
        tabAdapters[id] = tab
        return tab
    }

    func windowAdapter(_ id: UUID) -> ExtensionWindow {
        if let existing = windowAdapters[id] { return existing }
        let window = ExtensionWindow(id: id, host: self)
        windowAdapters[id] = window
        return window
    }

    var primaryWindowAdapter: ExtensionWindow? { snapshot.primaryWindow.map(windowAdapter) }
}

extension ExtensionGrants {

    /// Sets the context's four grant tables to exactly these, with no expiry.
    @MainActor
    func apply(to context: WKWebExtensionContext) {
        func permissions(_ names: Set<String>) -> [WKWebExtension.Permission: Date] {
            Dictionary(uniqueKeysWithValues: names.map { (WKWebExtension.Permission(rawValue: $0), Date.distantFuture) })
        }
        func patterns(_ strings: Set<String>) -> [WKWebExtension.MatchPattern: Date] {
            let parsed = strings.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
            return Dictionary(parsed.map { ($0, Date.distantFuture) }) { first, _ in first }
        }
        context.grantedPermissions = permissions(grantedPermissions)
        context.deniedPermissions = permissions(deniedPermissions)
        context.grantedPermissionMatchPatterns = patterns(grantedPatterns)
        context.deniedPermissionMatchPatterns = patterns(deniedPatterns)
    }
}
