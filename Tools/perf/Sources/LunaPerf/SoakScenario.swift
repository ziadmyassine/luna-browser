//
//  SoakScenario.swift
//  luna-perf
//
//  `soak <support> <pages> <minutes> [interval] [shown]`: installed extensions loaded
//  through BrowserKit's real `ExtensionManager`, `pages` live tabs on the
//  Spaces' extension controllers, and every process of the run sampled each
//  `interval` seconds until `minutes` are up. No window and no activation:
//  `run.sh soak` starts it as an ad-hoc signed `LSUIElement` app with its own
//  bundle ID and a scratch home, which is what keeps it off the screen and
//  out of the owner's profile and defaults.
//
//  `support` is a copy of an Application Support folder: `luna.sqlite` for the
//  Spaces and which extension is on where, `Extensions/` for the extensions
//  themselves, and an optional `defaults.plist` whose `luna.extensions.` keys
//  are applied first (the shim's grants and settings, and whether a Space's
//  extensions share its sign-ins).
//
//  `shown` is how many of the Spaces, in sidebar order, stand in a window;
//  the rest load their extensions only when shown, which a soak never does.
//  Every Space by default.
//

import AppKit
import BrowserKit
import WebKit

@MainActor
func runSoak(_ arguments: [String]) {
    let support = URL(filePath: arguments[1], directoryHint: .isDirectory)
    let pageCount = Int(arguments.count > 2 ? arguments[2] : "") ?? 6
    let minutes = Double(arguments.count > 3 ? arguments[3] : "") ?? 10
    let interval = Double(arguments.count > 4 ? arguments[4] : "") ?? 30
    let shownCount = Int(arguments.count > 5 ? arguments[5] : "")

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()

    guard let (manager, spaces) = openProfile(support) else { return }
    let browser = SoakBrowser(shown: Set(spaces.prefix(shownCount ?? spaces.count).map(\.id)))
    manager.browser = browser
    let list = spaces.map { space in
        (
            id: space.id,
            dataStore: WKWebsiteDataStore(forIdentifier: space.dataStoreIdentifier),
            sharesSessions: UserDefaults.standard.bool(forKey: "luna.extensions.sharesSessions.\(space.id.uuidString)")
        )
    }
    let controllers = list.map { manager.controller(forSpace: $0.id, dataStore: $0.dataStore, sharesSessions: $0.sharesSessions) }

    // Extensions and pages start together, as they do at launch: Luna starts
    // its extensions once the window is up, and the restored tab loads then too.
    var extensionsStarted = false
    Task { @MainActor in
        await manager.start(spaces: list)
        extensionsStarted = true
    }
    var tabs: [TabController] = []
    autoreleasepool {
        for index in 0..<pageCount {
            let space = index % list.count
            let tab = TabController(id: UUID(), dataStore: list[space].dataStore, webExtensionController: controllers[space])
            tab.load(URL(string: pages[index % pages.count])!)
            tabs.append(tab)
        }
        pump(seconds: 120) { !extensionsStarted || tabs.contains { $0.webView?.isLoading ?? false } }
    }
    // Settle: late subresources and the first JIT tiers are not growth.
    pump(seconds: 15)

    let names = controllers.flatMap(\.extensionContexts).map(\.webExtension.displayName).compactMap(\.self)
    print("SOAK start: \(spaces.count) Space(s), \(pageCount) page(s), \(names.count) extension context(s) "
          + "[\(names.joined(separator: ", "))], \(Int(minutes)) min every \(Int(interval)) s, pid \(getpid())")
    fflush(stdout)

    let samples = sample(tabs: tabs, controllers: controllers, minutes: minutes, every: interval)
    let trends = Soak.trends(samples)
    let offenders = Soak.offenders(trends)
    print(Soak.table(trends))
    let worst = trends.filter { $0.samples >= 3 }.max { $0.megabytesPerMinute < $1.megabytesPerMinute }
    print(String(
        format: "SOAK %@ %d page(s), %d extension context(s), %.0f min: worst %@ %+.1f MB/min (limit %.0f), %d process(es) over",
        (offenders.isEmpty ? "PASS" : "FAIL") as NSString, pageCount, names.count, minutes,
        (worst?.role ?? "none") as NSString, worst?.megabytesPerMinute ?? 0, Soak.limitMegabytesPerMinute, offenders.count
    ))
    fflush(stdout)

    manager.tearDown()
    for tab in tabs { tab.hibernate() }
}

/// The copied profile's extensions and Spaces, with its `luna.extensions.`
/// defaults applied first. A fresh profile has no Space yet; the pages still
/// need one to live in.
@MainActor
private func openProfile(_ support: URL) -> (ExtensionManager, [Space])? {
    if let saved = NSDictionary(contentsOf: support.appending(path: "defaults.plist")) as? [String: Any] {
        for (key, value) in saved where key.hasPrefix("luna.extensions.") {
            UserDefaults.standard.set(value, forKey: key)
        }
    }
    let store: BrowserStore
    do {
        store = try BrowserStore(path: support.appending(path: "luna.sqlite"))
    } catch {
        print("SOAK ERROR cannot open \(support.path)/luna.sqlite: \(error)")
        return nil
    }
    var spaces: [Space] = []
    var spacesRead = false
    Task { @MainActor in
        spaces = (try? await store.spaces()) ?? []
        spacesRead = true
    }
    pump(seconds: 10) { !spacesRead }
    if spaces.isEmpty { spaces = [Space(name: "Soak", symbolName: "moon.stars.fill", gradient: .defaultSpace, order: 0)] }
    let library = ExtensionLibrary(root: support.appending(path: "Extensions", directoryHint: .isDirectory))
    return (ExtensionManager(store: store, library: library), spaces)
}

/// Every process, every `interval` seconds, for `minutes`. Each sample is
/// printed as it is taken, so a run cut short still leaves its numbers.
@MainActor
private func sample(
    tabs: [TabController], controllers: [WKWebExtensionController], minutes: Double, every interval: Double
) -> [SoakSample] {
    let start = Date()
    var samples: [SoakSample] = []
    // A host's background web view is not there at every sample (a worker
    // between events has none), so a host keeps the name it was last seen with.
    var named: [Int32: String] = [:]
    while true {
        let elapsed = Date().timeIntervalSince(start)
        autoreleasepool {
            for var sample in sampleRun(tabs: tabs, controllers: controllers, at: elapsed) {
                if sample.role.hasPrefix("extension host (") {
                    named[sample.pid] = sample.role
                } else if sample.role == "extension host", let name = named[sample.pid] {
                    sample.role = name
                }
                samples.append(sample)
                print(String(format: "SOAKSAMPLE %.0f %d %.0f %@", sample.seconds, sample.pid, sample.megabytes, sample.role as NSString))
            }
        }
        fflush(stdout)
        guard elapsed + interval <= minutes * 60 else { return samples }
        pump(seconds: interval - Date().timeIntervalSince(start).truncatingRemainder(dividingBy: interval))
    }
}

/// Every process of this run, labelled. A WebContent process is a tab's when
/// a tab's web view reports it, an extension host otherwise: the harness
/// keeps no spare web view (`WebViewFactory.keepsSpare` is off), so there is
/// nothing else it could be.
@MainActor
private func sampleRun(tabs: [TabController], controllers: [WKWebExtensionController], at seconds: Double) -> [SoakSample] {
    var roles: [Int32: String] = [getpid(): "harness"]
    for tab in tabs {
        guard let view = tab.webView, let pid = processIdentifier(of: view) else { continue }
        let host = tab.state.url?.host() ?? "?"
        roles[pid] = roles[pid].map { "\($0), \(host)" } ?? "tab \(host)"
    }
    // Which extensions a host runs, where WebKit says. `_backgroundWebView` is
    // SPI, read behind `responds(to:)`, and the host is still labelled without it.
    var hosted: [Int32: [String]] = [:]
    for context in controllers.flatMap(\.extensionContexts) {
        let selector = NSSelectorFromString("_backgroundWebView")
        guard context.responds(to: selector),
              let view = context.value(forKey: "_backgroundWebView") as? WKWebView,
              let pid = processIdentifier(of: view)
        else { continue }
        hosted[pid, default: []].append(context.webExtension.displayName ?? context.uniqueIdentifier)
    }

    let table = Measure.processTable()
    return ([getpid()] + Measure.webKitHelpers(ownedBy: getpid()).sorted()).compactMap { pid in
        guard let kilobytes = Measure.physFootprintKB(pid) else { return nil }
        let name = (table[pid] as NSString?)?.lastPathComponent ?? "?"
        let role: String
        if let known = roles[pid] {
            role = known
        } else if name.hasSuffix("Networking") {
            role = "Networking"
        } else if name.hasSuffix("GPU") {
            role = "GPU"
        } else if let extensions = hosted[pid] {
            role = "extension host (\(extensions.sorted().joined(separator: ", ")))"
        } else {
            role = "extension host"
        }
        return SoakSample(seconds: seconds, pid: pid, role: role, megabytes: Double(kilobytes) / 1024)
    }
}

/// `_webProcessIdentifier` is SPI with no public equivalent, read behind
/// `responds(to:)`; zero means the view has no process yet.
@MainActor
private func processIdentifier(of view: WKWebView) -> Int32? {
    let selector = NSSelectorFromString("_webProcessIdentifier")
    guard view.responds(to: selector), let pid = view.value(forKey: "_webProcessIdentifier") as? Int32, pid > 0 else { return nil }
    return pid
}

/// One window in each shown Space, and no tabs: the soak's pages are its own,
/// not the browser's.
@MainActor
private final class SoakBrowser: ExtensionBrowser {
    private let windows: [UUID: UUID]

    init(shown: Set<UUID>) { windows = Dictionary(uniqueKeysWithValues: shown.map { ($0, UUID()) }) }

    func extensionWindows(inSpace space: UUID) -> (ids: [UUID], focused: UUID?) {
        windows[space].map { ([$0], nil) } ?? ([], nil)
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
