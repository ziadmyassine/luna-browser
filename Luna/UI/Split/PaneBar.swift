//
//  PaneBar.swift
//  Luna
//
//  The bar over one pane of a split (docs/SPLIT-VIEW-PLAN.md, "Pane bars"):
//  back and forward, the address with reload or stop, and Swap and Close pane.
//
//  It is §3.2b's page bar cut down to one pane, built from the same three
//  pieces rather than new ones: `NavCluster`, the page bar's `URLPillView`
//  (which carries reload, stop and §3.2c's load line), and a two-button
//  `SidebarActionCapsule`. It owns no tab; the split hands it a
//  `PaneBarModel` and hears back through the closures.
//
//  The address is not typed here. As on the page bar, a click hands the pill
//  to §9.1 (`onHandOff`), which commits to the active tab; the click asks for
//  focus first, so the active tab is this pane's.
//

import AppKit
import BrowserKit

/// What one pane's bar shows. A value, so the split can diff and hand it over
/// without the bar ever holding a tab.
struct PaneBarModel: Equatable {
    var url: URL?
    var title: String = ""
    var canGoBack = false
    var canGoForward = false
    var isLoading = false
    var progress: Double = 0
    var isFocused = true
}

@MainActor
final class PaneBar: NSView {

    /// §3.2b's row: the same 34 pt controls on the same band as the page bar,
    /// so a split and a lone page put their history and address on one line.
    static let height = Tokens.Metric.pageBar

    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onReload: (() -> Void)?
    var onStop: (() -> Void)?
    var onSwap: (() -> Void)?
    var onClose: (() -> Void)?
    /// The pill wants §9.1 standing in its place, as `PageChromeBar.onHandOff`.
    var onHandOff: ((CommandBarAnchor) -> Void)?
    /// Any press on the bar, control or not. Sent before the control's own
    /// closure, so whatever it does lands on a pane that is already focused.
    var onFocusRequest: (() -> Void)?

    // Internal for the tests.
    let nav = NavCluster()
    let pill = URLPillView()
    private(set) lazy var actions = SidebarActionCapsule(items: [
        (symbolName: "arrow.left.arrow.right", label: String(localized: "Swap Panes"), action: { [weak self] in
            self?.focusThen(self?.onSwap)
        }),
        (symbolName: "xmark", label: String(localized: "Close Pane"), action: { [weak self] in
            self?.focusThen(self?.onClose)
        })
    ])
    private(set) var model = PaneBarModel()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        pill.centresText = true
        pill.surface = .glass
        // Site settings act on the active tab from a pop-out this bar has no
        // anchor for yet; a glyph that does nothing is not shown.
        pill.sliders.isHidden = true
        nav.onBack = { [weak self] in self?.focusThen(self?.onBack) }
        nav.onForward = { [weak self] in self?.focusThen(self?.onForward) }
        pill.onReload = { [weak self] isLoading in
            self?.focusThen(isLoading ? self?.onStop : self?.onReload)
        }
        pill.onHandOff = { [weak self] in
            guard let self else { return }
            focusThen { self.onHandOff?(CommandBarAnchor(view: self.pill)) }
        }
        actions.setAccessibilityLabel(String(localized: "Pane"))
        for view in [nav, pill, actions] { addSubview(view) }
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        apply(model)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    private func focusThen(_ action: (() -> Void)?) {
        onFocusRequest?()
        action?()
    }

    // MARK: - State

    func update(_ next: PaneBarModel) {
        guard next != model else { return }
        apply(next)
    }

    private func apply(_ next: PaneBarModel) {
        let wasWidth = nav.intrinsicContentSize.width
        model = next
        nav.update(canGoBack: next.canGoBack, canGoForward: next.canGoForward)
        if pill.displayedURL != next.url { pill.show(url: next.url) }
        pill.setLoading(next.isLoading)
        // The model carries no tab, so the line is never told of a switch; the
        // split re-sends the state it switched to, and rule 2 holds per load.
        pill.setLoad(TabState(isLoading: next.isLoading, progress: next.progress), for: nil)
        applyInk()
        setAccessibilityLabel(next.title.isEmpty ? String(localized: "Pane bar") : next.title)
        needsLayout = true
        guard nav.intrinsicContentSize.width != wasWidth else { return }
        // The cluster has grown or lost forward; the pill beside it travels
        // with the capsule's edge, as on the page bar.
        Tokens.Motion.animate(Tokens.Motion.sidebarCollapse) { context in
            context.allowsImplicitAnimation = true
            placeControls()
        }
    }

    /// The focused pane's address at full ink, the other's at `Text.secondary`
    /// — dimmer, and still above §21.4's floor, because it is still an address
    /// someone reads.
    ///
    /// The pill sets its own field to `Text.primary` whenever the appearance
    /// changes, so this is re-applied from `updateLayer`, which runs after.
    private func applyInk() {
        pill.field.textColor = model.isFocused ? Tokens.Text.primary : Tokens.Text.secondary
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        applyInk()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // MARK: - Layout

    override func layout() {
        super.layout()
        // Bounds-derived frames never animate — see `Motion.immediately`.
        Tokens.Motion.immediately { placeControls() }
    }

    /// History at the leading inset, the capsule at the trailing one, and the
    /// pill between them: `pageBarPillWidth` at most, centred on the bar
    /// where it fits, as `PageChromeBar` places its own.
    private func placeControls() {
        let side = Tokens.Metric.urlPill.height
        let originY = bounds.midY - side / 2
        let navWidth = nav.intrinsicContentSize.width
        let actionsWidth = actions.intrinsicContentSize.width
        nav.frame = NSRect(x: Tokens.Metric.pageBarInset, y: originY, width: navWidth, height: side).pixelAligned
        actions.frame = NSRect(
            x: bounds.maxX - Tokens.Metric.pageBarInset - actionsWidth,
            y: originY,
            width: actionsWidth,
            height: side
        ).pixelAligned
        let left = nav.frame.maxX + Tokens.Metric.chromeGapWide
        let right = actions.frame.minX - Tokens.Metric.chromeGapWide
        let width = min(Tokens.Metric.pageBarPillWidth, max(right - left, 0))
        pill.frame = NSRect(
            x: min(max(bounds.midX - width / 2, left), max(right - width, left)),
            y: originY,
            width: width,
            height: side
        ).pixelAligned
    }

    // MARK: - Pointer

    /// A press on the bar between its controls: the controls answer their own
    /// and report focus through `focusThen`.
    override func mouseDown(with event: NSEvent) {
        onFocusRequest?()
    }

    /// The bar sits inside the page area, which does not move the window.
    override var mouseDownCanMoveWindow: Bool { false }
}
