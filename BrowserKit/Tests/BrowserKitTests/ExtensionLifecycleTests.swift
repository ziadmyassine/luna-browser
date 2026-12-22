import Foundation
import Testing
import WebKit
@testable import BrowserKit

/// When an extension's background runs, and what brings it back or sends it
/// away: started at load only when it is persistent, recovered on a backoff,
/// cycled under memory pressure or past a size.
@Suite("Extension lifecycle", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct ExtensionLifecycleTests {

    static let fixture = ExtensionInstallTests.fixtures.appending(path: "FixtureExtension")

    /// WebKit loads a service worker on demand (WKWebExtensionContext.h,
    /// `loadBackgroundContent`); starting every one at launch kept all of them,
    /// and their process, in memory in every Space for good.
    @Test func startsOnlyAPersistentBackgroundAtLoad() async throws {
        let (host, dataStore) = Self.makeHost()
        defer { Self.finish(host, dataStore) }
        var starts = 0
        host.backgroundStarter = { _ in
            starts += 1
            return true
        }

        try await host.load("lunafixture", from: Self.fixture, grants: ExtensionGrants())
        #expect(starts == 0, "a service worker was started eagerly")

        try await host.load("lunapersistent", from: try Self.persistentFixture(), grants: ExtensionGrants())
        #expect(starts == 1)
    }

    /// A background that keeps failing is taken up again after 60 s, 5 min
    /// and 30 min, then left alone: reloading it every minute for good kept a
    /// broken extension churning a process all day.
    @Test func recoveryBacksOffThenStops() async throws {
        let (host, dataStore) = Self.makeHost()
        defer { Self.finish(host, dataStore) }
        var starts = 0
        host.backgroundStarter = { _ in
            starts += 1
            return false
        }
        let start = Date()
        var clock = start
        host.now = { clock }
        try await host.load("lunafixture", from: Self.fixture, grants: ExtensionGrants())

        var reattached: [TimeInterval] = []
        for offset: TimeInterval in [0, 10, 61, 300, 361, 2000, 2161, 100_000, 10_000_000] {
            clock = start.addingTimeInterval(offset)
            let before = host.contexts["lunafixture"]
            await host.recover("lunafixture")
            if host.contexts["lunafixture"] !== before { reattached.append(offset) }
        }
        #expect(reattached == [0, 61, 361, 2161])
        #expect(starts == 0, "recovery started a service worker WebKit would load on demand")

        // Loading it again, as a reload or a switch does, starts the count over.
        try await host.load("lunafixture", from: Self.fixture, grants: ExtensionGrants())
        let before = host.contexts["lunafixture"]
        await host.recover("lunafixture")
        #expect(host.contexts["lunafixture"] !== before)
    }

    // MARK: - Memory

    /// Critical pressure sends every non-persistent background away: the
    /// context is unloaded and attached again, and nothing starts until
    /// WebKit needs it.
    @Test func criticalPressureCyclesContextsWithoutStartingThem() async throws {
        let installed = try await Self.installedFixture()
        let manager = installed.manager, spaceID = installed.spaceID, id = installed.id, starts = installed.starts
        let before = try #require(manager.context(id, inSpace: spaceID))

        await manager.relieve(.normal)
        #expect(manager.context(id, inSpace: spaceID) === before)

        await manager.relieve(.critical)
        let after = try #require(manager.context(id, inSpace: spaceID))
        #expect(after !== before, "the context was not cycled")
        #expect(starts.count == 0)
        manager.tearDown()
    }

    /// A warning spares a Space someone has a live tab in.
    @Test func aWarningCyclesOnlySpacesWithNoLiveTab() async throws {
        let installed = try await Self.installedFixture()
        let manager = installed.manager, busy = installed.spaceID, id = installed.id
        let browser = OneLiveTabBrowser(space: busy)
        manager.browser = browser
        let busyBefore = manager.context(id, inSpace: busy)

        await manager.relieve(.warning)
        #expect(manager.context(id, inSpace: busy) === busyBefore)

        browser.live = nil
        await manager.relieve(.warning)
        #expect(manager.context(id, inSpace: busy) !== busyBefore)
        manager.tearDown()
    }

    /// The size cap: a background process past it is cycled; one under it,
    /// or one whose process was never seen, is left alone.
    @Test func aBackgroundPastTheCapIsCycled() async throws {
        let installed = try await Self.installedFixture()
        let manager = installed.manager, spaceID = installed.spaceID, id = installed.id, starts = installed.starts
        var size = ExtensionManager.footprintCap + 1
        var pid: pid_t?
        manager.backgroundPID = { _ in pid }
        manager.footprint = { _ in size }
        let first = manager.context(id, inSpace: spaceID)

        await manager.checkSizes()
        #expect(manager.context(id, inSpace: spaceID) === first, "cycled with no process to measure")

        pid = 4242
        size = 100 << 20
        await manager.checkSizes()
        #expect(manager.context(id, inSpace: spaceID) === first)

        size = ExtensionManager.footprintCap + 1
        await manager.checkSizes()
        #expect(manager.context(id, inSpace: spaceID) !== first)
        #expect(starts.count == 0)
        manager.tearDown()
    }

    /// WebKit unloads an idle worker's page every half minute or so but keeps
    /// its process, and the leak lives in the process. Measured only while the
    /// page was up, Bitwarden reached 790 MB without a single check seeing it.
    @Test func aProcessIsStillMeasuredWhileItsPageIsUnloaded() async throws {
        let installed = try await Self.installedFixture()
        let manager = installed.manager, spaceID = installed.spaceID, id = installed.id
        var size: UInt64 = 100 << 20
        var pid: pid_t? = 4242
        manager.backgroundPID = { _ in pid }
        manager.footprint = { _ in size }
        let first = manager.context(id, inSpace: spaceID)

        await manager.checkSizes()
        pid = nil
        size = ExtensionManager.footprintCap + 1
        await manager.checkSizes()
        #expect(manager.context(id, inSpace: spaceID) !== first, "the process went unmeasured while its page was away")
        manager.tearDown()
    }

    /// The app's case: WebKit has an idle worker's page unloaded at nearly
    /// every moment the two-minute timer looks, so a check alone never saw
    /// Bitwarden's process and it passed 1 GB. The page is up whenever the
    /// extension sends Luna a message, so the process is noted there.
    @Test func aProcessSeenOnlyWhileTheExtensionTalksIsCapped() async throws {
        let installed = try await Self.installedFixture()
        let manager = installed.manager, spaceID = installed.spaceID, id = installed.id
        var pageUp = false
        manager.backgroundPID = { _ in pageUp ? 4242 : nil }
        manager.footprint = { _ in ExtensionManager.footprintCap + 1 }
        let first = try #require(manager.context(id, inSpace: spaceID))
        let host = try #require(manager.existingHost(spaceID))

        await manager.checkSizes()
        #expect(manager.context(id, inSpace: spaceID) === first, "cycled with no process ever seen")

        pageUp = true
        host.webExtensionController(
            host.controller, sendMessage: ["word": "hello"], toApplicationWithIdentifier: "com.example.absent", for: first
        ) { _, _ in }
        pageUp = false
        #expect(manager.extensionProcesses().map(\.pid) == [4242])

        await manager.checkSizes()
        #expect(manager.context(id, inSpace: spaceID) !== first, "the process went unmeasured between messages")
        #expect(manager.extensionProcesses().isEmpty, "a cycled context kept its old process")
        manager.tearDown()
    }

    // MARK: - Helpers

    /// WebKit gives a context loaded again the content world of the one it
    /// replaced, in pages that were open, and runs its content scripts there
    /// again: they find what their first run left and stop, while that run's
    /// calls into the extension go unanswered for good. So a context with
    /// content in a live tab is left loaded; once the tab is gone it is cycled.
    @Test func aContextWithContentInALiveTabIsNotCycled() async throws {
        let (store, spaceID) = try await makeTemporaryStoreWithSpace()
        let manager = ExtensionManager(store: store, library: ExtensionLibrary(root: temporaryDirectory()))
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        let controller = manager.controller(forSpace: spaceID, dataStore: dataStore)
        let request = try await manager.prepareInstall(from: try Self.contentFixture())
        try await manager.install(request, granting: request.grantingEverything, inSpace: spaceID)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.webExtensionController = controller
        let tab = TabController(id: UUID(), dataStore: dataStore, webExtensionController: controller)
        let page = tab.activate(with: configuration)
        page.loadHTMLString("<p>open</p>", baseURL: URL(string: "https://example.com/")!)
        let browser = OneLiveTabBrowser(space: spaceID, live: tab, url: URL(string: "https://example.com/")!)
        manager.browser = browser
        let probe = { () async -> String? in
            let ask = "delete document.documentElement.dataset.storage; document.dispatchEvent(new Event('luna-probe')); 0"
            _ = try? await page.evaluateJavaScript(ask)
            for _ in 0 ..< 50 {
                let answer = try? await page.evaluateJavaScript("document.documentElement.dataset.storage || null") as? String
                if let answer { return answer }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return nil
        }
        let started = "document.documentElement.dataset.started || null"
        for _ in 0 ..< 100 where (try? await page.evaluateJavaScript(started) as? String) == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(await probe() == "ok", "the content script reaches the extension")
        let before = manager.context(request.id, inSpace: spaceID)

        await manager.relieve(.critical)
        manager.footprint = { _ in 4 << 30 }
        manager.backgroundPID = { _ in 1 }
        _ = manager.extensionProcesses()
        await manager.checkSizes()
        #expect(manager.context(request.id, inSpace: spaceID) === before)
        #expect(await probe() == "ok", "the content script in the open page still reaches the extension")

        browser.live = nil
        await manager.relieve(.critical)
        #expect(manager.context(request.id, inSpace: spaceID) !== before)
        manager.tearDown()
    }

    /// A worker, and a content script for example.com that answers a page
    /// event by writing to the extension's storage and reading it back.
    static func contentFixture() throws -> URL {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("""
        {
          "manifest_version": 3,
          "name": "Luna Content Fixture",
          "version": "1.0",
          "background": { "service_worker": "background.js" },
          "permissions": ["storage"],
          "host_permissions": ["https://example.com/*"],
          "content_scripts": [{ "matches": ["https://example.com/*"], "js": ["content.js"] }]
        }
        """.utf8).write(to: folder.appending(path: "manifest.json"))
        try Data("chrome.runtime.onInstalled.addListener(() => {});\n".utf8).write(to: folder.appending(path: "background.js"))
        try Data("""
        (() => {
          if (self.started) return;
          self.started = true;
          const root = document.documentElement;
          root.dataset.started = "yes";
          document.addEventListener("luna-probe", () => {
            chrome.storage.local.set({ at: Date.now() }).then(() => chrome.storage.local.get("at"))
              .then((v) => { root.dataset.storage = typeof v.at === "number" ? "ok" : "empty"; },
                (e) => { root.dataset.storage = e.message; });
          });
        })();
        """.utf8).write(to: folder.appending(path: "content.js"))
        return folder
    }

    final class Counter {
        var count = 0
    }

    /// The fixture installed in one Space, with starts counted.
    static func installedFixture() async throws -> Installed {
        let (store, spaceID) = try await makeTemporaryStoreWithSpace()
        let manager = ExtensionManager(store: store, library: ExtensionLibrary(root: temporaryDirectory()))
        let starts = Counter()
        manager.backgroundStarter = { _ in
            starts.count += 1
            return true
        }
        _ = manager.controller(forSpace: spaceID, dataStore: WKWebsiteDataStore(forIdentifier: UUID()))
        let request = try await manager.prepareInstall(from: fixture)
        try await manager.install(request, granting: request.grantingEverything, inSpace: spaceID)
        return Installed(manager: manager, spaceID: spaceID, id: request.id, starts: starts)
    }

    struct Installed {
        let manager: ExtensionManager
        let spaceID: UUID
        let id: String
        let starts: Counter
    }

    static func makeHost() -> (ExtensionHost, WKWebsiteDataStore) {
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        return (ExtensionHost(spaceID: UUID(), dataStore: dataStore), dataStore)
    }

    static func finish(_ host: ExtensionHost, _ dataStore: WKWebsiteDataStore) {
        host.tearDown()
        guard let identifier = dataStore.identifier else { return }
        let background = ExtensionHost.backgroundStoreIdentifier(forSpaceStore: identifier)
        Task { @MainActor in
            for id in [identifier, background] { try? await WKWebsiteDataStore.remove(forIdentifier: id) }
        }
    }

    /// A Manifest V2 background page that asks to stay in memory, which
    /// WebKit allows on macOS only.
    static func persistentFixture() throws -> URL {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("""
        {
          "manifest_version": 2,
          "name": "Luna Persistent Fixture",
          "version": "1.0",
          "background": { "scripts": ["background.js"], "persistent": true }
        }
        """.utf8).write(to: folder.appending(path: "manifest.json"))
        try Data("// Stays loaded.\n".utf8).write(to: folder.appending(path: "background.js"))
        return folder
    }
}

/// One Space with one tab, live until the test lets it go.
@MainActor
private final class OneLiveTabBrowser: ExtensionBrowser {
    let space: UUID
    let tab: Tab
    var live: TabController?

    init(space: UUID, live: TabController? = nil, url: URL = URL(string: "about:blank")!) {
        self.space = space
        tab = Tab(spaceID: space, url: url)
        self.live = live ?? TabController(id: tab.id, dataStore: .nonPersistent())
    }

    func extensionWindows(inSpace space: UUID) -> (ids: [UUID], focused: UUID?) { ([], nil) }
    func extensionTabs(inSpace space: UUID) -> [Tab] { space == self.space ? [tab] : [] }
    func activeTabID(inWindow window: UUID) -> UUID? { nil }
    func controller(for id: UUID) -> TabController? { id == tab.id ? live : nil }
    func activateTab(_ id: UUID) {}
    func closeTab(_ id: UUID) {}
    func loadURL(_ url: URL, inTab id: UUID) {}
    func openExtensionTab(url: URL?, inSpace space: UUID, configuration: WKWebViewConfiguration?, activate: Bool) -> UUID? {
        nil
    }
}
