//
//  BrowserWindow.swift
//  Luna
//
//  §22.6: one browser window, and everything that is built once per window.
//  A sidebar, a top bar, a page bar and a Command Bar are per window, and the
//  app holding one of each is what makes a second window's chrome overwrite
//  the first one's.
//
//  What stays on the app is what there is genuinely one of: the store, §9.3's
//  use counts, §15's download manager and the Settings window.
//  `AppDelegate+Windows.swift` assembles this; this is the box the assembly
//  goes into, plus the two things only a window can answer — what is on its
//  own content card, and which chrome it is wearing.
//
//  `session` is a `let` and may be shared: ordinary windows hold the one
//  session, because two copies of the tab list would race onto disk; a §5.6
//  window holds its own, which is what lets it be thrown away whole.
//

import AppKit
import BrowserKit

@MainActor
final class BrowserWindow {

    /// The name the session knows this window by (§22.6).
    let id = UUID()
    let session: BrowserSession
    let controller: BrowserWindowController
    let chrome = ChromeHostView()
    /// §5.6: the throwaway directory this window's session lives in, deleted
    /// when the window closes. Nil for an ordinary window, which shares the
    /// app's one session and its real database — and that is the whole of what
    /// `isPrivate` means, so it is read from here rather than stored twice.
    let privateHome: URL?
    var isPrivate: Bool { privateHome != nil }
    var activeSpaceID: UUID { session.activeSpaceID(inWindow: id) }

    var sidebar: SidebarViewController?
    var topBar: TopBarView?
    var pageChrome: PageChromeController?
    var commandBar: CommandBarController?
    var tabSwitcher: TabSwitcherController?
    var historyPanel: HistoryPanelController?
    /// §18.1's find in page, over whichever page this window is showing.
    var find: FindController?
    /// ⇧⌘M's comment mode; nil while it is off.
    var comments: CommentMode?
    /// The agent panel, made the first time it is asked for (`BrowserWindow+Agent`).
    var agentPanel: AgentPanelView?
    /// The session registration that redraws this window. Held here so a closed
    /// window stops being called without anyone having to remember to say so.
    var observation: ObservationToken?
    /// §3.2c's window-edge line. Two tokens — see `wireLoadLine`.
    var loadLineObservations: [ObservationToken] = []
    /// Where a file or link dragged over the window opens if it is let go of
    /// now — nil for where a new tab opens anyway (§6.6).
    private(set) var dropLanding: SidebarDestination?
    /// §10's panes, made the first time this window shows a split and kept for the next.
    private var splitContent: SplitContentView?
    /// A bar over each of them (§10, "Pane bars").
    private(set) lazy var paneBars = PaneBarsController(session: session, windowID: id)
    /// Whether the page is a split, which takes the window's own address off
    /// screen: each pane's bar already says it.
    private(set) var showsSplit = false
    /// §10.2's placeholder for a tab torn off over this window's page.
    private lazy var splitDropHover = SplitDropHover(host: controller.card)

    /// - Parameter controller: made by the caller, because the launch puts a
    ///   window on screen before there is a session to put in it — §19.1's
    ///   800 ms is a frame budget, not a disk budget.
    init(session: BrowserSession, controller: BrowserWindowController, privateHome: URL? = nil) {
        self.session = session
        self.controller = controller
        self.privateHome = privateHome
        session.openWindow(id)
    }

    // MARK: - What this window is showing

    /// Re-reads the session for this window alone. Structural only — a tab's
    /// progress and title reach their row through `addTabStateObserver`.
    ///
    /// `webView(for:)` wakes a cold tab, which is right for the one tab this
    /// window has selected and wrong for any other (§19.4). A window showing
    /// the same tab as another gets the same web view, and AppKit moves a view
    /// rather than copying it — so the page follows the window that asked last,
    /// which is the front one.
    func render() {
        controller.setContent(pageContent())
        let split = activeTabID.flatMap { session.split(containing: $0) }
        paneBars.show(split, in: split == nil ? nil : splitContent, focused: activeTabID)
        if (split != nil) != showsSplit {
            showsSplit = split != nil
            applySearchBarPlacement(animated: true)
        }
        nameTheWindow()
    }

    /// The selected tab's page, or §10's split when that tab is one of its panes. Every
    /// pane is on screen, so waking each is the §19.4 rule kept rather than broken.
    private func pageContent() -> NSView? {
        guard let active = activeTabID else { return nil }
        guard let split = session.split(containing: active) else { return session.webView(for: active) }
        var pages: [UUID: NSView] = [:]
        for id in split.tabIDs { pages[id] = session.webView(for: id) }
        let view = splitContent ?? makeSplitContent()
        view.show(split, pages: pages, focused: active)
        return view
    }

    private func makeSplitContent() -> SplitContentView {
        let view = SplitContentView()
        view.onFocusRequest = { [weak self] tabID in
            guard let self else { return }
            session.focusPane(tabID: tabID, inWindow: id)
        }
        view.onFractionsChange = { [weak self] splitID, fractions in
            self?.session.setFractions(fractions, of: splitID)
        }
        splitContent = view
        return view
    }

    /// The window's title, which §30.1 hides and macOS still reads: the Window
    /// menu, Mission Control and the app switcher all show it, and with two
    /// windows open a menu offering "Luna" and "Luna" is a menu that cannot be
    /// used. The page it is showing, or the Space it is standing in when it is
    /// showing none.
    private func nameTheWindow() {
        let page = activeTabID.flatMap { session.tab($0)?.title }
        let space = session.space(session.activeSpaceID(inWindow: id))?.name
        controller.window?.title = [page, space].compactMap { $0 }
            .first { !$0.isEmpty } ?? "Luna"
    }

    var activeTabID: UUID? { session.activeTabID(inWindow: id) }

    // MARK: - The chrome it wears

    /// `⌘S` and §3.1's toggle button: hide or show the sidebar, so the page
    /// takes the whole window.
    func toggleSidebar() {
        guard controller.canCollapseSidebar else { return }
        controller.setSidebarCollapsed(!controller.isSidebarCollapsed)
        pageChrome?.setSidebarShown(!controller.isSidebarCollapsed)
    }

    /// Puts the window into whichever chrome `Settings.chromeLayout` names.
    /// The cross-fade and the frame animation run on the same tick (§4.1).
    func applyChromeLayout(animated: Bool) {
        // Before the early return below, not after it. §3.2b's placement can
        // change while the layout does not, and it is the only setting here
        // whose effect is nothing at all if the chrome state happens to match.
        applySearchBarPlacement(animated: animated)
        let edge = Settings.sidebarEdge
        let state: ChromeState = switch Settings.chromeLayout {
        // A hidden sidebar stays hidden. `⌘S` and this setting are different
        // decisions, and rebuilding the state from the layout alone puts the
        // column back on screen every time any preference changes.
        case .sidebar where controller.isSidebarCollapsed: .sidebarCollapsed(edge: edge)
        case .sidebar: .sidebar(
            width: sidebar?.preferredWidth ?? Tokens.Metric.sidebarWidth.default,
            edge: edge
        )
        case .topBar: .topBar
        }
        // The handle drags the divider, and which way is "wider" depends on
        // which side the column is on.
        sidebar?.sidebarEdge = edge
        let sidebarShown = if case .sidebar = state { true } else { false }
        pageChrome?.setSidebarShown(sidebarShown)
        guard state != controller.chromeState else { return }
        chrome.setLayout(state)
        if animated {
            controller.setChromeState(state)
        } else {
            controller.setChromeStateWithoutAnimation(state)
        }
    }

    /// The sidebar drops the pill and the page bar picks it up, or the other
    /// way round. Both ends are told by one reader: `Settings.searchBarIsOnPage`
    /// resolves the placement against the layout, so the sidebar cannot end up
    /// having dropped its pill in a layout with no page bar to put it in.
    ///
    /// A split takes the address off screen in both places, and while it is up
    /// §3.2b's bar is down and the column keeps §3.1's buttons: what is left of
    /// the page bar without its address is a band over the panes' own bars.
    func applySearchBarPlacement(animated: Bool) {
        let onPage = Settings.searchBarIsOnPage && !showsSplit
        // §4's bar reads left to right, so a tab opening now goes at the end.
        session.opensTabsAtEnd = Settings.chromeLayout == .topBar
        sidebar?.setSearchBarOnPage(onPage, showsPill: !showsSplit)
        pageChrome?.setActive(onPage, animated: animated)
        // §3.2c's third listener: the window only wears the load line when
        // neither of the two above is showing an address.
        controller.setSearchBarOnPage(onPage)
    }

    // MARK: - §6.6's drop mark

    /// The list on screen, which draws the mark: none while the sidebar is
    /// hidden, which leaves nothing to draw it in.
    private var dropMarker: (any DropMarking)? {
        switch controller.chromeState {
        case .topBar: topBar
        case .sidebar: sidebar
        case .fullscreen: Settings.chromeLayout == .topBar ? topBar : sidebar
        case .sidebarCollapsed: nil
        }
    }

    /// A file or link dragged over the window, at `point`, or gone (nil).
    /// - Parameter overChrome: over the sidebar or the bar, where the mark
    ///   can follow the pointer; over the card it stands where a new tab
    ///   opens.
    func markDrop(at point: NSPoint?, overChrome: Bool) {
        guard let point else {
            sidebar?.clearDropMark()
            topBar?.clearDropMark()
            dropLanding = nil
            return
        }
        dropLanding = dropMarker?.markDrop(at: overChrome ? point : nil)
    }

    // MARK: - §10.2's drop on the page

    /// The edge of the page a tab torn off over `point` (on screen) would be
    /// split onto, or nil where it would not make a split: off this window's
    /// page, in its middle third, onto a page that is already a split, or a tab
    /// that cannot go beside the one showing (`canSplit`).
    func splitDropEdge(for tabID: UUID, atScreen point: NSPoint) -> SplitDropZone.Edge? {
        guard let window = controller.window, TabTearOff.windowNumber(at: point) == window.windowNumber,
              let active = activeTabID, session.split(containing: active) == nil,
              session.canSplit(tabID, withCurrent: active) else { return nil }
        let card = controller.card
        let local = card.convert(window.convertPoint(fromScreen: point), from: nil)
        return SplitDropZone.zone(for: local, in: card.bounds, isFlipped: card.isFlipped)
    }

    /// The torn-off tab moved to `point`, or the drag ended (nil).
    func hoverSplitDrop(_ tabID: UUID, atScreen point: NSPoint?) {
        splitDropHover.update(point.flatMap { splitDropEdge(for: tabID, atScreen: $0) })
    }

    /// Makes the split a drop at `point` asks for. False where it asks for none.
    func dropSplit(_ tabID: UUID, atScreen point: NSPoint) -> Bool {
        guard let edge = splitDropEdge(for: tabID, atScreen: point), let active = activeTabID else { return false }
        return session.makeSplit(with: tabID, beside: active, axis: edge.axis, first: edge.isFirst) != nil
    }

    // MARK: - Going away

    /// Drops this window's registrations and tells the session it has gone.
    /// The pages are not torn down — they belong to the session, and another
    /// window may be showing one. A private window's session is the exception
    /// and is ended by the app, which is the only thing that knows it was the
    /// last window on it.
    func close() {
        observation = nil
        loadLineObservations = []
        historyPanel = nil
        find = nil
        comments?.leave()
        commandBar = nil
        tabSwitcher?.cancel()
        tabSwitcher = nil
        session.closeWindow(id)
    }
}
