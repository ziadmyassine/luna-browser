import Foundation
import Testing
import WebKit
@testable import BrowserKit

/// §16.1 against a real `WKWebExtensionController`: the fixture extension's
/// service worker asks `tabs.query({})` and opens a tab carrying the count, so
/// one URL arriving proves the worker ran, the adapters answered, and
/// `openNewTab` reached the browser.
@Suite("Extension host (§16.1)", .serialized)
@MainActor
struct ExtensionHostTests {

    static let fixture = ExtensionInstallTests.fixtures.appending(path: "FixtureExtension")

    /// WebKit keeps no grants across launches; these are Luna's, applied
    /// before `load`, and a later set replaces them outright.
    @Test func appliesGrantsAndRevokesThem() async throws {
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: Self.fixture))
        let pattern = try WKWebExtension.MatchPattern(string: "https://example.com/*")

        ExtensionGrants(grantedPermissions: ["storage"], grantedPatterns: ["https://example.com/*"]).apply(to: context)
        #expect(context.permissionStatus(for: .storage) == .grantedExplicitly)
        #expect(context.permissionStatus(for: pattern) == .grantedExplicitly)

        ExtensionGrants(deniedPermissions: ["storage"]).apply(to: context)
        #expect(context.permissionStatus(for: .storage) == .deniedExplicitly)
        #expect(context.permissionStatus(for: pattern) != .grantedExplicitly)
    }

    /// Chrome grants only what a manifest names, and never asks for the rest.
    @Test func asksOnlyForWhatTheManifestDeclares() async throws {
        let fixture = try await WKWebExtension(resourceBaseURL: Self.fixture)

        #expect(fixture.declared(["storage", "webRequest"], as: .permissions) == ["storage"])
        #expect(fixture.declared(["https://example.com/*", "https://flagsapi.com/*"], as: .matchPatterns) == ["https://example.com/*"])
    }

    /// WebKit asks about the address of anything a page loads that an optional
    /// pattern covers, so an extension with `https://*/*` optional asked about
    /// every site. `permissions.request` comes as patterns, and still asks.
    @Test func asksForOptionalSitesOnlyWhenTheExtensionRequestsThem() async throws {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"""
        {"manifest_version": 3, "name": "Optional", "version": "1.0",
         "host_permissions": ["https://example.com/*"], "optional_host_permissions": ["https://*/*"]}
        """#.utf8).write(to: folder.appending(path: "manifest.json"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        defer { Self.remove(dataStore) }
        let host = ExtensionHost(spaceID: UUID(), dataStore: dataStore)
        let ui = AgreeingUI()
        host.ui = ui

        let url = try #require(URL(string: "https://addons-pa.clients6.google.com/v1"))
        let urls = await withCheckedContinuation { done in
            host.webExtensionController(host.controller, promptForPermissionToAccess: [url], in: nil, for: context) { allowed, _ in
                done.resume(returning: allowed)
            }
        }
        #expect(urls.isEmpty)
        #expect(ui.asked.isEmpty, "a page's own request reached the user as a prompt")

        let pattern = try WKWebExtension.MatchPattern(string: "https://*/*")
        let allowed = await withCheckedContinuation { done in
            host.webExtensionController(host.controller, promptForPermissionMatchPatterns: [pattern], in: nil, for: context) { allowed, _ in
                done.resume(returning: allowed.map(\.string))
            }
        }
        #expect(allowed == ["https://*/*"])
        #expect(ui.asked == [["https://*/*"]])
    }

    @Test func installsRunsAndComesBackAfterARelaunch() async throws {
        let (store, spaceID) = try await makeTemporaryStoreWithSpace()
        let library = ExtensionLibrary(root: temporaryDirectory())
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        defer { Self.remove(dataStore) }

        do {
            let browser = FakeBrowser(space: spaceID, tabCount: 2)
            let manager = ExtensionManager(store: store, library: library)
            manager.browser = browser
            _ = manager.controller(forSpace: spaceID, dataStore: dataStore)

            let request = try await manager.prepareInstall(from: Self.fixture)
            // The prompt lists every host pattern, not only the permissions.
            #expect(request.details.permissions.contains("storage"))
            #expect(request.details.hostPatterns == ["https://example.com/*"])
            #expect(!request.isUpdate)
            try await manager.install(request, granting: request.grantingEverything, inSpace: spaceID)

            try await waitUntil { browser.opened.contains { $0.query == "luna-fixture=2" } }
            let info = try #require(manager.extensions.first)
            #expect(info.details?.name == "Luna Fixture")
            #expect(info.enabledSpaces == [spaceID])
            #expect(info.grants[spaceID]?.grantedPermissions == ["storage"])
            manager.tearDown()
        }

        // The next launch: nothing in memory, grants and enablement from the
        // database, and the worker has to start again — the §4 trap is that
        // a registration left from the last run silently keeps it from doing so.
        let browser = FakeBrowser(space: spaceID, tabCount: 3)
        let manager = ExtensionManager(store: store, library: library)
        manager.browser = browser
        await manager.start(spaces: [(spaceID, dataStore, false)])
        try await waitUntil { browser.opened.contains { $0.query == "luna-fixture=3" } }

        // Uninstalling takes what it stored with it. WebKit keeps listing an
        // emptied record, so it is the size that says so.
        let controller = manager.controller(forSpace: spaceID, dataStore: dataStore)
        let id = try #require(manager.extensions.first?.id)
        func stored() async -> Int {
            await controller.dataRecords(ofTypes: WKWebExtensionController.allExtensionDataTypes)
                .filter { $0.uniqueIdentifier == id }.map(\.totalSizeInBytes).reduce(0, +)
        }
        #expect(await stored() > 0)
        try await manager.uninstall(id)
        #expect(await stored() == 0)
        manager.tearDown()
    }

    /// A tab's web view goes to WebKit only when it was built with this Space's
    /// controller. WebKit reads the controller back off the view without
    /// checking it, and a view made without one crashed the app inside
    /// `tabs.query` after a permission prompt.
    @Test func aTabsWebViewIsHandedOverOnlyWithItsSpacesController() async throws {
        let space = UUID()
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        defer { Self.remove(dataStore) }
        let host = ExtensionHost(spaceID: space, dataStore: dataStore)
        let wired = TabController(id: UUID(), dataStore: .nonPersistent(), webExtensionController: host.controller)
        let bare = TabController(id: UUID(), dataStore: .nonPersistent())
        wired.activate()
        bare.activate()
        let browser = LiveTabsBrowser(space: space, controllers: [wired, bare])
        host.browser = browser
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: Self.fixture))
        try host.controller.load(context)
        defer { try? host.controller.unload(context) }

        #expect(ExtensionTab(id: wired.id, host: host).webView(for: context) === wired.webView)
        #expect(ExtensionTab(id: bare.id, host: host).webView(for: context) == nil, "a view with no controller reached WebKit")
    }

    /// The pages' store is the switch (§3.11): the Space's own with sharing on,
    /// so a worker's requests carry its cookies, and the background store off,
    /// so the launch wipe of worker registrations touches no site.
    @Test func extensionPagesRunInTheSpacesStoreOnlyWhenItSharesSessions() throws {
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        defer { Self.remove(dataStore) }
        let background = ExtensionHost.backgroundStoreIdentifier(forSpaceStore: try #require(dataStore.identifier))

        let sharing = ExtensionHost(spaceID: UUID(), dataStore: dataStore, sharesSessions: true)
        #expect(sharing.controller.configuration.webViewConfiguration?.websiteDataStore.identifier == dataStore.identifier)
        #expect(sharing.pagesStore === dataStore)

        let apart = ExtensionHost(spaceID: UUID(), dataStore: dataStore)
        #expect(apart.controller.configuration.webViewConfiguration?.websiteDataStore.identifier == background)
        #expect(apart.pagesStore === apart.backgroundStore)
    }

    /// A new install is on in every Space, each with the answers given at
    /// install, and each can be switched off on its own; a Space made later
    /// starts with it on too (§16.6).
    @Test func enablesANewInstallInEverySpace() async throws {
        let (store, spaceA) = try await makeTemporaryStoreWithSpace()
        let spaceB = try await store.insertSpace(named: "Work")
        let manager = ExtensionManager(store: store, library: ExtensionLibrary(root: temporaryDirectory()))
        let request = try await manager.prepareInstall(from: Self.fixture)
        var refusing = request.grantingEverything
        refusing.grantedPatterns = []
        try await manager.install(request, granting: refusing, inSpace: spaceA)

        let info = try #require(manager.extensions.first)
        #expect(info.enabledSpaces == [spaceA, spaceB])
        #expect(info.grants[spaceA]?.deniedPatterns == ["https://example.com/*"])
        #expect(info.grants[spaceB] == info.grants[spaceA], "the other Space did not get the install's answers")

        try await manager.setEnabled(false, extension: request.id, inSpace: spaceB)
        #expect(manager.extensions.first?.enabledSpaces == [spaceA])
        let saved = try #require(try await store.installedExtensions().first?.1)
        #expect(Set(saved.filter(\.isEnabled).map(\.spaceID)) == [spaceA], "the switch was not saved")

        let spaceC = try await store.insertSpace(named: "Play")
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        defer { Self.remove(dataStore) }
        await manager.addSpace(spaceC, dataStore: dataStore)
        let later = try #require(manager.extensions.first)
        #expect(later.enabledSpaces == [spaceA, spaceC], "a new Space did not start with it on, or turned B back on")
        #expect(later.grants[spaceC] == later.grants[spaceA])

        // Off in every Space: a new Space follows them and leaves it off.
        for space in [spaceA, spaceC] { try await manager.setEnabled(false, extension: request.id, inSpace: space) }
        let spaceD = try await store.insertSpace(named: "Quiet")
        let quietStore = WKWebsiteDataStore(forIdentifier: UUID())
        defer { Self.remove(quietStore) }
        await manager.addSpace(spaceD, dataStore: quietStore)
        #expect(manager.extensions.first?.enabledSpaces.isEmpty == true, "a new Space turned on what every Space had off")

        manager.tearDown()
        try await manager.uninstall(request.id)
        #expect(manager.extensions.isEmpty)
        #expect(try await store.installedExtensions().isEmpty)
    }

    /// A Space's extensions start the first time a window shows it, and stay
    /// after: two Spaces with the same password manager ran it twice, one of
    /// them in a Space nobody had opened for days. Until then the Space still
    /// lists it and can switch it, without loading it.
    @Test func loadsASpacesExtensionsOnlyOnceItIsShown() async throws {
        let (store, spaceA) = try await makeTemporaryStoreWithSpace()
        let spaceB = try await store.insertSpace(named: "Work")
        let library = ExtensionLibrary(root: temporaryDirectory())
        let storeA = WKWebsiteDataStore(forIdentifier: UUID()), storeB = WKWebsiteDataStore(forIdentifier: UUID())
        defer { for dataStore in [storeA, storeB] { Self.remove(dataStore) } }
        let installer = ExtensionManager(store: store, library: library)
        let request = try await installer.prepareInstall(from: Self.fixture)
        try await installer.install(request, granting: request.grantingEverything, inSpace: spaceA)
        installer.tearDown()

        let browser = ShownSpacesBrowser(shown: [spaceA])
        let manager = ExtensionManager(store: store, library: library)
        manager.browser = browser
        await manager.start(spaces: [(spaceA, storeA, false), (spaceB, storeB, false)])
        #expect(manager.context(request.id, inSpace: spaceA) != nil)
        #expect(manager.context(request.id, inSpace: spaceB) == nil, "a Space no window shows loaded its extensions")
        #expect(manager.extensions.first?.enabledSpaces == [spaceA, spaceB])

        try await manager.setEnabled(false, extension: request.id, inSpace: spaceB)
        try await manager.setEnabled(true, extension: request.id, inSpace: spaceB)
        await manager.reload(request.id)
        #expect(manager.context(request.id, inSpace: spaceB) == nil, "a switch or reload loaded it before the Space was shown")

        browser.shown = [spaceB]
        manager.sync()
        try await waitUntil { manager.context(request.id, inSpace: spaceB) != nil }

        // Walking away from it does not send it away again.
        browser.shown = [spaceA]
        manager.sync()
        #expect(manager.context(request.id, inSpace: spaceB) != nil)
        manager.tearDown()
    }

    private static func remove(_ dataStore: WKWebsiteDataStore) {
        guard let identifier = dataStore.identifier else { return }
        let background = ExtensionHost.backgroundStoreIdentifier(forSpaceStore: identifier)
        Task { @MainActor in
            for id in [identifier, background] { try? await WKWebsiteDataStore.remove(forIdentifier: id) }
        }
    }
}

@MainActor
private func waitUntil(seconds: Double = 20, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() {
        guard Date() < deadline else {
            Issue.record("timed out after \(seconds) s")
            return
        }
        try await Task.sleep(for: .milliseconds(100))
    }
}

/// One window in one Space, holding `tabCount` hibernated tabs.
@MainActor
private final class FakeBrowser: ExtensionBrowser {
    let space: UUID
    let window = UUID()
    var tabs: [Tab]
    var active: UUID?
    var opened: [URL] = []

    init(space: UUID, tabCount: Int) {
        self.space = space
        tabs = (0..<tabCount).map { Tab(spaceID: space, url: URL(string: "https://example.org/\($0)")!) }
        active = tabs.first?.id
    }

    func extensionWindows(inSpace space: UUID) -> (ids: [UUID], focused: UUID?) {
        space == self.space ? ([window], window) : ([], nil)
    }

    func extensionTabs(inSpace space: UUID) -> [Tab] { space == self.space ? tabs : [] }
    func activeTabID(inWindow window: UUID) -> UUID? { active }
    func controller(for id: UUID) -> TabController? { nil }
    func activateTab(_ id: UUID) { active = id }
    func closeTab(_ id: UUID) { tabs.removeAll { $0.id == id } }
    func loadURL(_ url: URL, inTab id: UUID) {}

    func openExtensionTab(url: URL?, inSpace space: UUID, configuration: WKWebViewConfiguration?, activate: Bool) -> UUID? {
        let tab = Tab(spaceID: space, url: url ?? URL(string: "about:blank")!)
        tabs.append(tab)
        if let url { opened.append(url) }
        return tab.id
    }
}

/// One window whose tabs are live controllers the test built.
@MainActor
private final class LiveTabsBrowser: ExtensionBrowser {
    let space: UUID
    let window = UUID()
    let controllers: [TabController]
    let tabs: [Tab]

    init(space: UUID, controllers: [TabController]) {
        self.space = space
        self.controllers = controllers
        tabs = controllers.map { Tab(id: $0.id, spaceID: space, url: URL(string: "about:blank")!) }
    }

    func extensionWindows(inSpace space: UUID) -> (ids: [UUID], focused: UUID?) {
        space == self.space ? ([window], window) : ([], nil)
    }

    func extensionTabs(inSpace space: UUID) -> [Tab] { space == self.space ? tabs : [] }
    func activeTabID(inWindow window: UUID) -> UUID? { tabs.first?.id }
    func controller(for id: UUID) -> TabController? { controllers.first { $0.id == id } }
    func activateTab(_ id: UUID) {}
    func closeTab(_ id: UUID) {}
    func loadURL(_ url: URL, inTab id: UUID) {}
    func openExtensionTab(url: URL?, inSpace space: UUID, configuration: WKWebViewConfiguration?, activate: Bool) -> UUID? {
        nil
    }
}

/// Windows standing in whichever Spaces the test says, one each, with no tabs.
@MainActor
private final class ShownSpacesBrowser: ExtensionBrowser {
    var shown: Set<UUID>
    private var windows: [UUID: UUID] = [:]

    init(shown: Set<UUID>) { self.shown = shown }

    func extensionWindows(inSpace space: UUID) -> (ids: [UUID], focused: UUID?) {
        guard shown.contains(space) else { return ([], nil) }
        let window = windows[space, default: UUID()]
        windows[space] = window
        return ([window], nil)
    }

    func extensionTabs(inSpace space: UUID) -> [Tab] { [] }
    func activeTabID(inWindow window: UUID) -> UUID? { nil }
    func controller(for id: UUID) -> TabController? { nil }
    func activateTab(_ id: UUID) {}
    func closeTab(_ id: UUID) {}
    func loadURL(_ url: URL, inTab id: UUID) {}
    func openExtensionTab(url: URL?, inSpace space: UUID, configuration: WKWebViewConfiguration?, activate: Bool) -> UUID? {
        nil
    }
}

/// Says yes to everything, and keeps what it was asked.
@MainActor
private final class AgreeingUI: ExtensionUI {
    var asked: [Set<String>] = []
    func extensionActionDidUpdate(_ action: WKWebExtension.Action, extensionID: String, spaceID: UUID) {}
    func extensionsDidLoad(inSpace spaceID: UUID) {}
    func presentPopup(for action: WKWebExtension.Action, extensionID: String, spaceID: UUID) throws {}
    func shownPopup(extensionID: String, spaceID: UUID) -> WKWebExtension.Action? { nil }
    func promptForAccess(_ prompt: ExtensionPermissionPrompt) async -> Set<String> {
        asked.append(prompt.items)
        return prompt.items
    }
}
