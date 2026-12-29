//
//  TabListController.swift
//  Luna
//
//  The §3.4 list. An `NSTableView`, deliberately: §19.1 asks for 120 fps with
//  40+ rows, and a table recycles row views, lays out only what is visible and,
//  with a fixed `rowHeight`, never asks a row its height while scrolling — a
//  stack of 40 live views in a scroll view re-lays the whole column per frame.
//  It also gives arrow keys, type-ahead (`typeSelectStringFor`) and per-row
//  VoiceOver for free (§7.4, §21.1). Not `NSOutlineView`: the Essentials grid is
//  a header above the scroll view, not a parent node.
//
//  The selected pill and the hover fill are one view each, moved between rows:
//  §6's 0.20 s spring needs a single view, and a scroll then allocates no glass.
//

import AppKit
import BrowserKit

@MainActor
final class TabListController: NSObject {

    /// `SidebarScrollView`, not `NSScrollView`, so §30.9's swipe works over the
    /// rows too — see there.
    let scrollView: NSScrollView = SidebarScrollView()

    var onActivateTab: ((UUID) -> Void)?
    var onCloseTab: ((UUID) -> Void)?
    var onToggleMute: ((UUID) -> Void)?
    /// §17.8: the row's camera or microphone was pressed.
    var onStopDevices: ((UUID) -> Void)?
    var onAddTab: (() -> Void)?
    /// §3.4b: the chevron on a group header, or Enter on one.
    var onToggleGroup: ((UUID) -> Void)?
    /// §3.4b's group menu, bound to one group — `BrowserSession.groupMenuActions(for:)`.
    var groupMenuActions: ((UUID) -> GroupMenu.Actions?)?
    /// §3.4b: a right-click on the column's empty plane asked for a folder.
    var onNewGroup: (() -> Void)?
    /// §3.4b: a folder's name was typed on its own row and confirmed.
    var onRenameGroup: ((UUID, String) -> Void)?

    /// §3.4b's icon, picked from macOS's emoji palette on the folder's own row.
    var onSetGroupIcon: ((UUID, String) -> Void)?

    /// §3.4a's rename, typed on the row. Blank means "give the name back to the
    /// page" — `BrowserSession.renameTab` is where that is read.
    var onRenameTab: ((UUID, String) -> Void)?
    /// §3.4a's menu, bound to one tab — `BrowserSession.tabMenuActions(for:)`. Nil leaves
    /// the rows with no context menu rather than a shorter one: a second, smaller answer
    /// to the same right-click is exactly what §3.4a exists to avoid.
    var menuActions: ((UUID) -> TabMenu.Actions?)?
    /// The same menu for several marked tabs — `BrowserSession.tabMenuActions(for:)`.
    var manyMenuActions: (([UUID]) -> TabMenu.ManyActions?)?
    /// ⌘V on the list, with where the links land.
    var onPasteLinks: ((SidebarDestination) -> Void)?

    private(set) var list = SidebarList()
    /// What the list was last handed, so a drag can rebuild the rows with
    /// §3.4b's rule revealed without the sidebar having to hand them over again.
    private var shown: (saved: [SidebarSlot], today: [SidebarSlot], essentials: [Tab]) = ([], [], [])
    /// A §6.6 lift is up, so the saved tier's rule is out whether or not
    /// anything is saved — see `SidebarList`'s header.
    private var isRevealingSaved = false
    /// A private window's own (§5.6) — see `BrowserSession.icons`.
    var icons = SidebarIcons.shared
    /// Tabs shown under their folded folder — `BrowserSession.folderPeeks`.
    /// Set before `show`, which rebuilds with it.
    var peekingTabIDs: Set<UUID> = []
    /// §10's splits in this list, each as its tabs in pane order —
    /// `SidebarList.init(splits:)`. Set before `show`, like `peekingTabIDs`.
    var splitPanes: [[UUID]] = []
    /// A split row's pane was pressed: that pane's tab, which focuses it.
    var onSelectPane: ((UUID) -> Void)?
    /// ⌥-click on a row: that tab beside the one on screen (§10.2).
    var onSplitWithCurrent: ((UUID) -> Void)?
    /// The menu on a split's row, bound to the split holding that tab.
    var splitMenuActions: ((UUID) -> SplitMenu.Actions?)?
    /// False in a §5.6 private window — see `BrowserSession.allowsPinning`.
    /// §3.4b's kept tier is then not a place a drop can land, so the rule stays
    /// away even under a lift.
    var allowsPinning = true {
        didSet { if allowsPinning != oldValue { rebuild() } }
    }
    /// The §3.4b folder a lift is currently aimed inside, or nil for a drop
    /// that is landing loose. What it draws is `groupDrop`.
    var groupDropID: UUID?
    /// §6.6's box round the folder a tab is being filed into — see
    /// `SidebarGroupDropView`. One for the list, like the two pills, and for
    /// the same reason: a lift is in one place.
    let groupDrop = SidebarGroupDropView()
    /// Where a file or link dragged over the window would open — the same
    /// dashed box, a row tall, in the gap the list opens for it. See
    /// `TabListController+DropMark.swift`.
    let dropMark = SidebarGroupDropView()
    /// The list has opened a gap for a file or a link rather than for a lift.
    var isMarkingDrop = false
    /// Live per-tab state, pushed in by `BrowserSession.onTabStateChange`.
    var liveStates: [UUID: TabState] = [:]
    /// Muted tabs (§3.4a), mirrored from `BrowserSession.mutedTabIDs` so a row can draw
    /// its speaker without asking. The session is the truth — it is what re-asserts the
    /// mute on a tab waking from hibernation — and `SidebarViewController.refresh()` is
    /// what keeps the two in step.
    var mutedTabIDs: Set<UUID> = []
    /// Tabs that draw the cup, mirrored from `BrowserSession.keptAwakeTabIDs`
    /// the way `mutedTabIDs` is.
    var keptAwakeTabIDs: Set<UUID> = []
    /// Folders a Luna Control client is working in, mirrored from
    /// `BrowserSession.controlledGroupIDs` the way `mutedTabIDs` is.
    var controlledGroupIDs: Set<UUID> = [] {
        didSet {
            for (id, plate) in controlPlates { plate.isWorking = controlledGroupIDs.contains(id) }
        }
    }
    /// `BrowserSession.controlledTabs`, the same way.
    var workingTabs: [UUID: ControlFace] = [:] { didSet { if workingTabs != oldValue { movePills() } } }
    /// The outline round each tab an agent is acting on, by tab.
    var tabGlows: [UUID: RowPillView] = [:]
    /// `BrowserSession.controlBadges`, the same way.
    var controlBadges: [UUID: String] = [:]
    /// `BrowserSession.controlNeedsYouTabs`, the same way.
    var needsYouTabs: Set<UUID> = []
    /// `BrowserSession.astroWorkingTabs`, the same way.
    var astroTabs: Set<UUID> = []
    /// `BrowserSession.controlFaces`, the same way.
    var controlFaces: [UUID: ControlFace] = [:] {
        didSet { if controlFaces != oldValue { movePills(animated: false) } }
    }
    /// The outline round each Luna Control folder, by folder. One per folder
    /// rather than one for the list, unlike `groupPlate`: every agent's
    /// folder wears its own at once.
    var controlPlates: [UUID: RowPillView] = [:]

    let table = SidebarTableView()
    /// Not private, for the same reason `list` and `table` are not: the two
    /// pills and everything that places them live in
    /// `TabListController+Pills.swift`, and Swift's `private` is file-scoped.
    let selectionPill = RowPillView(role: .selected)
    let hoverPill = RowPillView(role: .hover)
    /// §3.4b's plate round the folder under the pointer. One for the
    /// list, like the pills: the pointer is in one folder at a time.
    let groupPlate = RowPillView(role: .folder)
    /// The row under the pointer. Internal for `+Content.swift`'s sake, which
    /// is what decides whether a row draws its close chip or its speaker.
    private(set) var hoveredRow: Int?
    var activeTabID: UUID?
    /// The tab on screen before the last press selected another — what §10.2's
    /// drop on the page puts the pressed one beside (`TabTearOff.Request.beside`).
    var tabBeforePress: UUID?
    var isApplyingSelection = false
    /// A press landed on a tab row. `SidebarTabDragController` runs the rest
    /// of the gesture from here — see `SidebarTabDrag.swift` for why the list
    /// does not use `NSTableView`'s own drag and drop for this.
    /// - Returns: whether the press became §6.6's lift. A folder's header uses
    ///   the answer to decide whether the gesture was a fold or a move.
    var onTabPress: ((_ row: Int, _ event: NSEvent) -> Bool)?
    /// The row being carried, while §6.6's lift is up. Its view is hidden: the
    /// lift is standing in for it. Internal because the gesture lives in
    /// `TabListController+Lift.swift`, as `isApplyingSelection` is for the
    /// delegate next door.
    var draggedRow: Int?
    /// Whether a lift is up over this list at all. Not the same question as
    /// `draggedRow != nil`: a tile carried down from the §3.3 grid has no row
    /// here to be carried from, and the gap it opens is still the list's to
    /// draw. See `beginIncomingDrag()`.
    var isDragging = false
    /// Set while the rows slide after a change to the list — a fold, a tab
    /// opening or closing — so the pills move on the rows' own clock rather
    /// than their usual spring, which settled after the rows and trailed them.
    var pillClock: MotionSpec?
    /// Where the lift would land, in row space — or nil while it is over the
    /// §3.3 grid, where the list's answer is "nowhere, close up".
    var gapRow: Int?
    /// What the lift carries besides its own row — see `SidebarList.init(carrying:)`.
    var carriedIDs: Set<UUID> = []
    /// Tabs marked with ⌘- and ⇧-click, the selected one among them, and the
    /// pill each of the others wears. See `TabListController+Marking.swift`.
    var markedTabIDs: Set<UUID> = []
    var markPills: [UUID: RowPillView] = [:]
    /// The hover card's lines for a tab — `BrowserSession.hoverCardSummary`.
    /// Nil leaves the list with no card. See `TabListController+HoverCard.swift`.
    var hoverCardSummary: ((UUID) -> TabHoverCard.Summary?)?
    var hoverCard: TabHoverCard?
    var hoverRestTimer: Timer?
    var hoverCardMonitor: Any?

    override init() {
        super.init()
        buildTable()
        buildScrollView()
    }

    private func buildTable() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.usesAutomaticRowHeights = false
        table.rowHeight = Tokens.Metric.tabRowHeight
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        // §30.7: unselected rows have no background at all, and the selected
        // one is our own glass pill — AppKit must not paint either.
        table.selectionHighlightStyle = .none
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.onRowPress = { [weak self] row, event in self?.press(row: row, event: event) }
        // The pills are not rows: §3.7's resize re-lays every row and leaves
        // them at the old width until the next click. This is what moves them.
        table.onLayout = { [weak self] in
            self?.restoreGap()
            self?.movePills(animated: false)
        }
        table.onCommandKey = { [weak self] command in self?.handle(command) ?? false }
        table.onFocusChange = { [weak self] in self?.movePills() }
        table.onHover = { [weak self] row in self?.setHovered(row) }
        table.onContextMenu = { [weak self] row in self?.contextMenu(forRow: row) }
        table.onPaste = { [weak self] in self?.pasteLinks() }

        for pill in [selectionPill, hoverPill, groupPlate] {
            pill.alphaValue = 0
            table.addSubview(pill, positioned: .below, relativeTo: nil)
        }
        table.addSubview(groupDrop, positioned: .below, relativeTo: nil)
        table.addSubview(dropMark, positioned: .below, relativeTo: nil)
    }

    /// No scroller at all, which `.overlay` is not: overlay draws over the
    /// content, and the content is a pill inset 8 pt from the sidebar's edge
    /// with the close affordance a `rowInset` inside that — so it came down on
    /// the one strip of the row the pointer is already on, narrow as it faded
    /// in and then knob-and-track wide as soon as the pointer neared it, which
    /// over this list is nearly always: the pointer is here to use the list.
    ///
    /// Nothing is lost with it gone: a scroller is a place to drag and a
    /// read-out of position; the first is the wheel, the trackpad, the arrow
    /// keys and `scrollRowToVisible`, and the second the rows say better.
    /// Hence the property, not a scroller subclass drawing nothing: that is
    /// still a view AppKit lays out, hit-tests and hands to VoiceOver.
    private func buildScrollView() {
        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.contentView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
    }

    // MARK: - Content

    /// The rows, and whether what changed is an edit to this list or a
    /// different list entirely — a Space switch, `replacing`. `apply` fades
    /// removed rows over `tabInsert`, and `NSTableView` keeps a removed row on
    /// screen for its animation, so a switch diffed in left the old Space's
    /// tabs fading over the new one. `SidebarViewController` already
    /// cross-fades the whole column; the rows must not add a second transition.
    func show(
        saved: [SidebarSlot],
        today: [SidebarSlot],
        essentials: [Tab],
        activeTabID: UUID?,
        replacing: Bool = false
    ) {
        shown = (saved, today, essentials)
        rebuild(activeTabID: .some(activeTabID), replacing: replacing)
    }

    /// Re-derives the rows from what was last handed over and diffs them in.
    ///
    /// Separate from `show` because two things change the rows without changing
    /// the tabs: a §3.4b group folding, and a lift starting or ending — which
    /// brings the saved tier's rule out and puts it away again.
    /// - Parameter activeTabID: the selection to apply, or nothing at all to
    ///   keep the one already on screen. A double optional because `.some(nil)`
    ///   is "no row is selected": a single optional read a Space whose last
    ///   page had just closed as "leave it alone", so §3.4's pill stayed on the
    ///   closed row and the next `⌘W` let that row go.
    func rebuild(activeTabID: UUID?? = nil, replacing: Bool = false) {
        let next = SidebarList(
            saved: shown.saved,
            today: shown.today,
            essentials: shown.essentials,
            revealingSaved: isRevealingSaved,
            pinning: allowsPinning,
            peeking: peekingTabIDs,
            carrying: carriedIDs,
            splits: splitPanes
        )
        let diff = next.rows.difference(from: list.rows)
        list = next
        pruneMarks()
        pillClock = replacing || diff.isEmpty ? nil : Tokens.Motion.tabInsert
        defer { pillClock = nil }
        if replacing {
            table.reloadData()
            table.needsLayout = true
        } else if diff.isEmpty {
            refreshVisibleRows()
        } else {
            apply(diff)
        }
        // The selection pill springs from the row it was on to the row it is
        // on, which across a replacement is a spring between two unrelated
        // rows — it has to be placed, not flown.
        setActive(activeTabID ?? self.activeTabID, movingPills: !replacing)
    }

    /// §3.4b: the rule comes out for the length of a drag, because a zone you
    /// cannot see is a zone you cannot aim at. A no-op once something is saved,
    /// where the rule is already there.
    func setRevealingSaved(_ revealing: Bool) {
        guard isRevealingSaved != revealing else { return }
        isRevealingSaved = revealing
        rebuild()
    }

    /// Rebuilds every row from scratch and re-places the pills.
    ///
    /// `show(_:activeTabID:)` diffs and does nothing when the rows are
    /// unchanged, which is right on every path but one: coming back from a
    /// layout where this list was hidden, the rows are unchanged and the row
    /// views are gone. This is the path for that.
    func reload() {
        table.reloadData()
        table.needsLayout = true
        movePills()
    }

    // MARK: - Selection and hover

    private func setActive(_ id: UUID?, movingPills animated: Bool = true) {
        activeTabID = id
        // The selected tab is always one of the marked ones; going anywhere
        // else is leaving them.
        if let id, !markedTabIDs.contains(id) { clearMarks() }
        isApplyingSelection = true
        if let id, let row = list.row(of: id) {
            table.selectRowIndexes([row], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        isApplyingSelection = false
        refreshVisibleRows(movingPills: animated)
    }

    func setHovered(_ row: Int?) {
        guard row != hoveredRow else { return }
        let previous = hoveredRow
        hoveredRow = row
        // `previous` can name a row that is gone: a folder that went with its
        // last tab took rows from under the pointer, and asking the table for
        // a row past its end throws.
        for index in [previous, row].compactMap({ $0 }) where index < table.numberOfRows {
            guard let view = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? SidebarRowView else {
                continue
            }
            view.isHovered = index == row
            view.configure(content(for: index))
        }
        movePills()
        hoverCardFollow(row)
    }

    // MARK: - Commands

    /// A press on a row, which is the whole mouse gesture: `NSTableView`'s own
    /// `mouseDown` runs a tracking loop that never lets go until mouse-up, and
    /// §6.6's lift needs the drags. See `SidebarTabDrag.swift`.
    private func press(row: Int, event: NSEvent) {
        table.window?.makeFirstResponder(table)
        switch list[row] {
        case let .tab(id):
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option, list.panes(at: row) == nil {
                onSplitWithCurrent?(id)
                return
            }
            guard !mark(id, for: event) else { return }
            press(tab: id, row: row, event: event)
        case let .group(id):
            // A folder's header does two things, told apart by whether the hand
            // moved. Still there it folds — the whole header, not only the
            // chevron, because a heading over a list is the affordance and a
            // 16 pt glyph is a smaller target than the thing it is about. Moved
            // it lifts, because a folder is a slot in §3.4b's list like any
            // other and has to be movable to be arranged.
            //
            // The lift runs the event loop itself, so this cannot ask first: by
            // the time there is an answer the gesture is over, and the answer
            // is what it returns.
            guard onTabPress?(row, event) != true else { return }
            onToggleGroup?(id)
        case .addTab:
            guard Self.isClick(event, on: row, in: table) else { return }
            onAddTab?()
        case .separator, .groupEnd, .none:
            // Furniture. Dragging it moves the window, like the rest of the
            // sidebar's plane (§30.1).
            table.window?.performDrag(with: event)
        }
    }

    /// Waits out the gesture and reports whether it ended on the same row —
    /// AppKit's own "did the click land" rule, which `super.mouseDown` would
    /// have applied for us.
    private static func isClick(_ event: NSEvent, on row: Int, in table: NSTableView) -> Bool {
        guard let window = table.window else { return false }
        while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            guard next.type == .leftMouseUp else { continue }
            return table.row(at: table.convert(next.locationInWindow, from: nil)) == row
        }
        return false
    }
}

// MARK: - From the keyboard, outside the class body for its length limit

extension TabListController {

    /// Moves the selection by `offset` tab rows and activates what it lands on
    /// (§7.4's `⌘⌥←/→`). Public so the window's key map can drive it.
    func selectAdjacentTab(offset: Int) {
        guard !list.listed.isEmpty else { return }
        let current = list.listed.firstIndex { $0.id == activeTabID } ?? 0
        let next = (current + offset + list.listed.count) % list.listed.count
        onActivateTab?(list.listed[next].id)
    }

    private func handle(_ command: SidebarTableView.Command) -> Bool {
        switch command {
        case .previousTab: selectAdjacentTab(offset: -1)
        case .nextTab: selectAdjacentTab(offset: 1)
        case .confirm:
            switch list[table.selectedRow] {
            case .addTab: onAddTab?()
            case let .group(id): onToggleGroup?(id)
            default: return false
            }
        case .close:
            return closeSelected()
        case .cancel:
            return clearMarksFromKeyboard()
        }
        return true
    }

    /// §21.2, contract rule 4: Increase Contrast is not an appearance.
    func accessibilityDisplayOptionsChanged() {
        selectionPill.needsDisplay = true
        hoverPill.needsDisplay = true
        let visible = table.rows(in: table.visibleRect)
        for row in visible.lowerBound ..< visible.upperBound {
            let view = table.view(atColumn: 0, row: row, makeIfNecessary: false)
            (view as? SidebarRowView)?.accessibilityDisplayOptionsChanged()
            (view as? SidebarSplitRow)?.accessibilityDisplayOptionsChanged()
        }
    }
}

// MARK: - Applying a diff

extension TabListController {

    fileprivate func apply(_ diff: CollectionDifference<SidebarRow>) {
        // §6: 0.22 s, fade, no list jump. `CollectionDifference` iterates
        // removals descending then insertions ascending, which is exactly the
        // order `NSTableView` wants.
        let effect: NSTableView.AnimationOptions = Tokens.Motion.reduceMotion ? [] : .effectFade
        Tokens.Motion.animate(Tokens.Motion.tabInsert) { _ in
            table.beginUpdates()
            for change in diff {
                switch change {
                case let .remove(offset, _, _): table.removeRows(at: [offset], withAnimation: effect)
                case let .insert(offset, _, _): table.insertRows(at: [offset], withAnimation: effect)
                }
            }
            // A folder's own row changes height as it opens or folds, and the
            // diff never touches it: the row is the same row either way.
            let headers = list.rows.indices.filter { if case .group = list.rows[$0] { true } else { false } }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(headers))
            table.endUpdates()
        } completion: { [weak self] in
            // Once more with the rows settled. A Luna Control folder closed
            // from its menu left its outline standing, empty, until the next
            // click in the column placed the pills again.
            MainActor.assumeIsolated { self?.movePills(animated: false) }
        }
        // The rows moved under a pointer that did not: a fold from the
        // keyboard left `hoveredRow` naming whatever slid into its old index,
        // and §3.4b's plate went round that row's folder.
        if hoveredRow != nil, let window = table.window {
            let row = table.row(at: table.convert(window.mouseLocationOutsideOfEventStream, from: nil))
            setHovered(row >= 0 ? row : nil)
        }
        refreshVisibleRows()
    }
}
