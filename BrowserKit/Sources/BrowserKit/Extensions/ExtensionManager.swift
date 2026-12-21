import Foundation
import WebKit

/// Luna's extensions (§16): one ``ExtensionHost`` per Space, the installed
/// set, and the API a future Extensions UI calls. There is no UI here, and
/// nothing a web page can reach — every entry point is Luna's own.
///
/// State lives in three places and this keeps them agreeing: the database
/// (installed, enabled per Space, grants per Space), the folders under the
/// library root, and the contexts loaded into each Space's controller.
@MainActor
public final class ExtensionManager {

    public weak var browser: (any ExtensionBrowser)? {
        didSet { for host in hosts.values { host.browser = browser } }
    }

    /// Set by the UI when it exists. Until then every decision that needs a
    /// person gets the safe answer — see ``ExtensionUI``.
    public weak var ui: (any ExtensionUI)? {
        didSet { for host in hosts.values { host.ui = ui } }
    }

    /// What the shim asks that only the app can answer — see ``ExtensionServices``.
    public weak var services: (any ExtensionServices)? {
        didSet { for host in hosts.values { host.services = services } }
    }

    private let store: BrowserStore
    private let library: ExtensionLibrary
    /// Handed to every host; tests count the starts.
    var backgroundStarter: BackgroundStarter = { await ExtensionHost.startBackground($0) }
    /// Which process runs a context's background, and how big it is: the size
    /// cap's two readings, replaced in tests.
    var backgroundPID: (WKWebExtensionContext) -> pid_t? = { ExtensionFootprint.backgroundPID(of: $0) }
    var footprint: (pid_t) -> UInt64? = { ExtensionFootprint.isWebContent($0) ? ProcessFootprint.of(pid: $0) : nil }
    private var sizeTimer: Timer?
    private var isCheckingSizes = false
    private var hasCheckedSizes = false
    private var hosts: [UUID: ExtensionHost] = [:]
    private var installed: [String: Installed] = [:]
    /// Spaces whose contexts wait for a window to show them. The same six
    /// extensions on in two Spaces ran every background twice, one set in a
    /// Space nobody had opened for days. Once shown a Space keeps them for the
    /// session: unloading on a switch would restart each on the way back.
    private var unshown: Set<UUID> = []
    private var hasStarted = false
    /// The last Space load queued. A Space shown while launch is still loading
    /// waits its turn: loads close together failed some workers for good (§4).
    private var spaceLoads: Task<Void, Never>?

    private struct Installed {
        var record: ExtensionRecord
        var spaces: [UUID: ExtensionSpaceRecord]
        var details: ExtensionDetails?
    }

    /// The gap between one context load and the next at launch. Loading them
    /// together failed some workers and WebKit never retried (§4, Search); the
    /// spike held with 400 ms and each background awaited in between.
    static let launchStagger: Duration = .milliseconds(400)

    public init(store: BrowserStore, library: ExtensionLibrary) {
        self.store = store
        self.library = library
    }

    // MARK: - Spaces

    /// The Space's controller, made on first use. The session hands it to every
    /// web view it builds in that Space. `sharesSessions` is read when the host
    /// is made and not again: every web view binds the controller, so the
    /// store it chose is settled until the next launch.
    public func controller(
        forSpace spaceID: UUID, dataStore: WKWebsiteDataStore, sharesSessions: Bool = false
    ) -> WKWebExtensionController {
        host(forSpace: spaceID, dataStore: dataStore, sharesSessions: sharesSessions).controller
    }

    private func host(forSpace spaceID: UUID, dataStore: WKWebsiteDataStore, sharesSessions: Bool) -> ExtensionHost {
        if let existing = hosts[spaceID] { return existing }
        let host = ExtensionHost(spaceID: spaceID, dataStore: dataStore, sharesSessions: sharesSessions)
        host.browser = browser
        host.ui = ui
        host.services = services
        host.store = store
        host.native = ExtensionNative(ownFolder: library.nativeHostsFolder)
        host.backgroundStarter = backgroundStarter
        host.backgroundPID = { [weak self] in self?.backgroundPID($0) }
        host.onGrantsChanged = { [weak self] id, grants in self?.remember(grants, for: id, inSpace: spaceID) }
        hosts[spaceID] = host
        host.sync()
        return host
    }

    /// Reads what is installed and loads it, one context at a time, spaced
    /// out. Call once, after the first window is on screen (§4).
    public func start(spaces: [(id: UUID, dataStore: WKWebsiteDataStore, sharesSessions: Bool)]) async {
        startSizeChecks()
        try? FileManager.default.removeItem(at: library.root.appending(path: ".staging"))
        for (record, rows) in (try? await store.installedExtensions()) ?? [] {
            var details: ExtensionDetails?
            if let directory = try? library.directory(for: record.id) { details = await Self.details(directory) }
            installed[record.id] = Installed(
                record: record,
                spaces: Dictionary(rows.map { ($0.spaceID, $0) }) { first, _ in first },
                details: details
            )
        }
        for space in spaces {
            _ = host(forSpace: space.id, dataStore: space.dataStore, sharesSessions: space.sharesSessions)
            if !isShown(space.id) { unshown.insert(space.id) }
        }
        hasStarted = true
        for space in spaces where !unshown.contains(space.id) {
            await queueLoad(ofSpace: space.id).value
        }
    }

    /// A Space made after `start`, or one brought back: it follows the Spaces
    /// already there (§16.6). An extension on in any of them is on here, with
    /// the answers given at install; one switched off in every Space stays off,
    /// because a new Space turning back on what the user turned off everywhere
    /// undoes their choice. The host is made here rather than with the Space's
    /// first web view, because only `start` and a switch load contexts into one.
    public func addSpace(_ spaceID: UUID, dataStore: WKWebsiteDataStore, sharesSessions: Bool = false) async {
        _ = host(forSpace: spaceID, dataStore: dataStore, sharesSessions: sharesSessions)
        if hasStarted, !isShown(spaceID) { unshown.insert(spaceID) }
        let missing = extensions.filter { info in
            let rows = installed[info.id]?.spaces ?? [:]
            return rows[spaceID] == nil && (rows.isEmpty || rows.values.contains(where: \.isEnabled))
        }
        for (index, info) in missing.enumerated() {
            if index > 0 { try? await Task.sleep(for: Self.launchStagger) }
            try? await setEnabled(true, extension: info.id, inSpace: spaceID)
        }
    }

    /// A Space is being deleted: its contexts go, and so does the extension
    /// storage under its controller. Its database rows cascade with the Space.
    public func removeSpace(_ spaceID: UUID) async {
        unshown.remove(spaceID)
        guard let host = hosts.removeValue(forKey: spaceID) else { return }
        host.tearDown()
        await host.removeStoredData(of: nil)
        for id in installed.keys { installed[id]?.spaces[spaceID] = nil }
    }

    /// Unloads every context, for a session going away. The hosts stay, so a
    /// web view built afterwards still gets its Space's controller.
    public func tearDown() {
        sizeTimer?.invalidate()
        sizeTimer = nil
        for host in hosts.values { host.tearDown() }
    }

    /// The browser's windows or tabs changed shape. A Space a window has just
    /// come to starts its extensions, after the switch is on screen.
    public func sync() {
        for host in hosts.values { host.sync() }
        for spaceID in unshown where isShown(spaceID) {
            unshown.remove(spaceID)
            let load = queueLoad(ofSpace: spaceID)
            Task {
                await load.value
                ui?.extensionsDidLoad(inSpace: spaceID)
            }
        }
    }

    public func tabDidChange(_ id: UUID, state: TabState) {
        for host in hosts.values { host.tabDidChange(id, state: state) }
    }

    // MARK: - Listing

    /// Every installed extension, oldest install first.
    public var extensions: [ExtensionInfo] {
        installed.values.sorted { $0.record.installedAt < $1.record.installedAt }.map { entry in
            ExtensionInfo(
                id: entry.record.id,
                source: entry.record.source,
                details: entry.details,
                enabledSpaces: Set(entry.spaces.values.filter(\.isEnabled).map(\.spaceID)),
                grants: entry.spaces.mapValues(\.grants)
            )
        }
    }

    /// The extension's action as it stands in `tab` — or its default, for nil.
    /// Nil when it is not running in that Space.
    public func action(for id: String, tab: UUID?, inSpace spaceID: UUID) -> WKWebExtension.Action? {
        guard let host = hosts[spaceID], let context = host.contexts[id] else { return nil }
        return context.action(for: tab.flatMap(host.tabAdapter))
    }

    /// What pressing the extension's button does: WebKit runs the action and,
    /// if it has one, asks ``ExtensionUI/presentPopup(for:extensionID:spaceID:)``.
    /// An extension that asked for its side panel to open on a press gets that
    /// instead, as in Chrome.
    public func performAction(for id: String, tab: UUID?, inSpace spaceID: UUID) {
        guard let host = hosts[spaceID], let context = host.contexts[id] else { return }
        host.shim.lastPress[id] = Date()
        if host.opensPanelOnPress(id) { return host.openPanel(context) }
        context.performAction(for: tab.flatMap(host.tabAdapter))
    }

    // MARK: - Install

    /// Unpacks and reads a folder, `.zip` or `.crx` for the install prompt.
    /// Nothing is installed until ``install(_:granting:inSpace:)``.
    public func prepareInstall(from file: URL) async throws -> ExtensionInstallRequest {
        try await request(for: try await library.stage(file))
    }

    /// The same for the Chrome Web Store's current build of `webStoreID`.
    public func prepareInstall(webStoreID: String) async throws -> ExtensionInstallRequest {
        try await request(for: try await library.stageFromWebStore(id: webStoreID))
    }

    private func request(for staged: StagedExtension) async throws -> ExtensionInstallRequest {
        do {
            let webExtension = try await WKWebExtension(resourceBaseURL: staged.directory)
            return ExtensionInstallRequest(
                id: staged.id,
                source: staged.source,
                details: ExtensionDetails(webExtension, directory: staged.directory),
                isUpdate: installed[staged.id] != nil,
                staged: staged
            )
        } catch {
            await library.discard(staged)
            throw error
        }
    }

    public func cancelInstall(_ request: ExtensionInstallRequest) async {
        await library.discard(request.staged)
    }

    /// Installs with the user's answer, given in `spaceID`. A new install is on
    /// in every Space, each with that answer (§16.6); whatever the request
    /// listed and `granting` leaves out is recorded as refused. An update keeps
    /// every other Space's answers and on or off, and reloads it where it runs.
    public func install(_ request: ExtensionInstallRequest, granting: ExtensionGrants, inSpace spaceID: UUID) async throws {
        let isNew = installed[request.id] == nil
        let everySpace = isNew ? try await store.spaces().map(\.id) : []
        for host in hosts.values { host.unload(request.id) }
        let directory = try await library.commit(request.staged)
        var grants = granting
        grants.deniedPermissions.formUnion(Set(request.details.permissions).subtracting(granting.grantedPermissions))
        grants.deniedPatterns.formUnion(Set(request.details.hostPatterns).subtracting(granting.grantedPatterns))
        let record = installed[request.id]?.record ?? ExtensionRecord(id: request.id, source: request.source)
        let row = ExtensionSpaceRecord(extensionID: request.id, spaceID: spaceID, isEnabled: true, grants: grants)
        try await store.saveExtension(record, in: row)

        var entry = installed[request.id] ?? Installed(record: record, spaces: [:])
        entry.spaces[spaceID] = row
        for space in everySpace where space != spaceID {
            let elsewhere = ExtensionSpaceRecord(extensionID: request.id, spaceID: space, isEnabled: true, grants: grants)
            try await store.saveExtensionSpace(elsewhere)
            entry.spaces[space] = elsewhere
        }
        entry.details = await Self.details(directory)
        installed[request.id] = entry
        // One Space at a time, spaced as `start` spaces them: loads close
        // together failed some workers for good (§4).
        var loaded = 0
        for (space, row) in entry.spaces where row.isEnabled && !unshown.contains(space) {
            guard let host = hosts[space] else { continue }
            if loaded > 0 { try? await Task.sleep(for: Self.launchStagger) }
            await load(request.id, into: host, grants: row.grants)
            loaded += 1
        }
    }

    /// Removes it everywhere, with what it stored under each Space's controller.
    public func uninstall(_ id: String) async throws {
        guard installed.removeValue(forKey: id) != nil else { throw ExtensionError.unknownExtension }
        for host in hosts.values {
            await host.removeStoredData(of: id)
            host.unload(id)
        }
        try await store.deleteExtension(id: id)
        try await library.remove(id)
        ExtensionHost.forgetShimState(of: id)
    }

    // MARK: - Per Space (§16.6)

    /// Turning an extension on in a Space it has never run in carries over the
    /// answers the user gave at install: the consent was to the extension, and
    /// the prompt would ask the same questions again.
    public func setEnabled(_ enabled: Bool, extension id: String, inSpace spaceID: UUID) async throws {
        guard let entry = installed[id] else { throw ExtensionError.unknownExtension }
        let inherited = (entry.spaces.values.first(where: \.isEnabled) ?? entry.spaces.values.first)?.grants
        var row = entry.spaces[spaceID]
            ?? ExtensionSpaceRecord(extensionID: id, spaceID: spaceID, isEnabled: false, grants: inherited ?? ExtensionGrants())
        guard row.isEnabled != enabled else { return }
        row.isEnabled = enabled
        try await store.saveExtensionSpace(row)
        installed[id]?.spaces[spaceID] = row
        guard let host = hosts[spaceID], !unshown.contains(spaceID) else { return }
        if enabled { await load(id, into: host, grants: row.grants) } else { host.unload(id) }
    }

    /// Replaces the answers for one extension in one Space: a grant, a
    /// revocation, or both. A running context takes them at once.
    public func setGrants(_ grants: ExtensionGrants, extension id: String, inSpace spaceID: UUID) async throws {
        guard installed[id] != nil else { throw ExtensionError.unknownExtension }
        var row = installed[id]?.spaces[spaceID]
            ?? ExtensionSpaceRecord(extensionID: id, spaceID: spaceID, isEnabled: false, grants: grants)
        row.grants = grants
        try await store.saveExtensionSpace(row)
        installed[id]?.spaces[spaceID] = row
        hosts[spaceID]?.apply(grants, to: id)
    }

    /// Unloads and loads again in every Space it runs in — what a developer
    /// wants after editing an unpacked copy, and what recovers a wedged one.
    public func reload(_ id: String) async {
        guard let entry = installed[id] else { return }
        for (space, row) in entry.spaces where row.isEnabled && !unshown.contains(space) {
            guard let host = hosts[space] else { continue }
            await load(id, into: host, grants: row.grants)
        }
    }

    // MARK: - Plumbing

    private func load(_ id: String, into host: ExtensionHost, grants: ExtensionGrants) async {
        guard let directory = try? library.directory(for: id) else { return }
        // Off the main actor: the first launch after the shim changes reads
        // and rewrites every script and page an extension ships. An extension
        // it could not be written into still loads, as WebKit alone runs it.
        do {
            try await library.prepare(id)
        } catch {
            NSLog("Luna: the shim was not written into extension %@: %@", id, error.localizedDescription)
        }
        do {
            try await host.load(id, from: directory, grants: grants)
        } catch {
            NSLog("Luna: extension %@ did not load in Space %@: %@", id, host.spaceID.uuidString, error.localizedDescription)
        }
    }

    private func remember(_ grants: ExtensionGrants, for id: String, inSpace spaceID: UUID) {
        guard var row = installed[id]?.spaces[spaceID] else { return }
        row.grants = grants
        installed[id]?.spaces[spaceID] = row
        let store = store
        Task { try? await store.saveExtensionSpace(row) }
    }

    private static func details(_ directory: URL) async -> ExtensionDetails? {
        guard let webExtension = try? await WKWebExtension(resourceBaseURL: directory) else { return nil }
        return ExtensionDetails(webExtension, directory: directory)
    }
}

// MARK: - Spaces shown

extension ExtensionManager {

    @discardableResult
    private func queueLoad(ofSpace spaceID: UUID) -> Task<Void, Never> {
        let previous = spaceLoads
        let next = Task {
            await previous?.value
            await loadEnabled(inSpace: spaceID)
        }
        spaceLoads = next
        return next
    }

    /// Loads every extension on in `spaceID`, oldest install first, spaced out.
    /// Rows are read as each load comes up, so one switched off meanwhile is
    /// skipped and one a switch has already loaded is not loaded twice.
    private func loadEnabled(inSpace spaceID: UUID) async {
        let order = installed.sorted { $0.value.record.installedAt < $1.value.record.installedAt }.map(\.key)
        for id in order {
            guard let host = hosts[spaceID], host.contexts[id] == nil,
                  let row = installed[id]?.spaces[spaceID], row.isEnabled else { continue }
            await load(id, into: host, grants: row.grants)
            try? await Task.sleep(for: Self.launchStagger)
        }
    }

    /// A window stands in the Space. With no browser there are no windows to
    /// wait for, and every Space counts as shown.
    private func isShown(_ spaceID: UUID) -> Bool {
        guard let browser else { return true }
        return !browser.extensionWindows(inSpace: spaceID).ids.isEmpty
    }
}

// MARK: - Memory

extension ExtensionManager {

    /// The most one extension background process may hold before it is
    /// cycled. Measured 2026-12-18 with the owner's six extensions: the five
    /// healthy ones stayed at or under 192 MB, while Bitwarden's process grew
    /// 35 to 57 MB a minute from about 270 MB and passed 1 GB before WebKit
    /// replaced it. Twice the largest healthy host leaves room for a busy
    /// moment; with a check every two minutes a leak is stopped near 500 MB.
    static let footprintCap: UInt64 = 400 << 20
    static let sizeCheckInterval: TimeInterval = 120

    /// Sends extension backgrounds away so macOS gets their memory back. Under
    /// critical pressure every Space's; under a warning only those of Spaces
    /// with no live tab, where nothing is using them. A persistent page, an
    /// extension whose popup is open and one with content in a live tab
    /// (`ExtensionHost.cycle`) are left running. The tab lifecycle calls this
    /// from its own pressure handler.
    public func relieve(_ pressure: MemoryPressure) async {
        let spaces: [ExtensionHost]
        switch pressure {
        case .normal: return
        case .warning: spaces = hosts.values.filter { !hasLiveTab(inSpace: $0.spaceID) }
        case .critical: spaces = Array(hosts.values)
        }
        var cycled = 0
        for host in spaces {
            for (id, context) in host.contexts
            where !context.webExtension.hasPersistentBackgroundContent && host.openPopupURL(of: context) == nil {
                // Spaced as `start` spaces loads (§4).
                if cycled > 0 { try? await Task.sleep(for: Self.launchStagger) }
                if await host.cycle(id) { cycled += 1 }
            }
        }
        let level = String(describing: pressure)
        extensionLog.notice("memory pressure \(level, privacy: .public): cycled \(cycled) extension contexts")
    }

    /// Cycles every context whose background process is over `footprintCap`.
    /// Contexts that share a process go together: the process is what is big.
    func checkSizes() async {
        guard !isCheckingSizes else { return }
        isCheckingSizes = true
        defer { isCheckingSizes = false }
        if !hasCheckedSizes {
            hasCheckedSizes = true
            let contexts = hosts.values.flatMap(\.contexts.values)
            let up = contexts.filter { backgroundPID($0) != nil }.count
            extensionLog.notice("""
                size cap: first check, \(contexts.count) contexts, \(up) with a background page up now, \
                \(self.extensionProcesses().count) background processes known
                """)
        }
        let processes = extensionProcesses()
        for process in processes {
            guard let host = hosts[process.spaceID], let bytes = footprint(process.pid), bytes > Self.footprintCap else { continue }
            for id in process.extensionIDs {
                let space = process.spaceID, pid = process.pid, megabytes = bytes >> 20
                guard await host.cycle(id) else { continue }
                extensionLog.notice(
                    "size cap: cycled \(id, privacy: .public), process \(pid) held \(megabytes) MB, Space \(space, privacy: .public)"
                )
            }
        }
    }

    /// Each extension background process known now, with the extensions in
    /// it. A process stays listed while its page is unloaded; see
    /// `ExtensionHost.backgroundProcesses`.
    public func extensionProcesses() -> [ExtensionProcess] {
        hosts.values.flatMap { host in
            for context in host.contexts.values { host.noteBackgroundProcess(of: context) }
            return Dictionary(grouping: host.backgroundProcesses, by: \.value).map { pid, entries in
                ExtensionProcess(pid: pid, extensionIDs: entries.map(\.key).sorted(), spaceID: host.spaceID)
            }
        }.sorted { ($0.spaceID.uuidString, $0.pid) < ($1.spaceID.uuidString, $1.pid) }
    }

    private func startSizeChecks() {
        guard sizeTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: Self.sizeCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.checkSizes() }
            }
        }
        // §19.6: nothing here is worth waking an idle Mac on the second.
        timer.tolerance = 30
        sizeTimer = timer
    }

    private func hasLiveTab(inSpace spaceID: UUID) -> Bool {
        guard let browser else { return false }
        return browser.extensionTabs(inSpace: spaceID).contains { browser.controller(for: $0.id) != nil }
    }

    func context(_ id: String, inSpace spaceID: UUID) -> WKWebExtensionContext? { hosts[spaceID]?.contexts[id] }

    func existingHost(_ spaceID: UUID) -> ExtensionHost? { hosts[spaceID] }
}
