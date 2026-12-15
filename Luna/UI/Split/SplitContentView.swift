//
//  SplitContentView.swift
//  Luna
//
//  §10's split on the content card: one pane per tab, laid out by `SplitLayout`, with a
//  divider between each pair. The card holds this in place of a lone web view, so
//  `ContentCardView` still holds one `content`.
//
//  Each pane is a bar slot over a page. The slot takes no height until a bar is put in
//  it (`setBar(_:forPane:)`), so a split with no bars is two pages edge to edge.
//

import AppKit
import BrowserKit
import WebKit

@MainActor
final class SplitContentView: NSView {

    /// A pane was clicked: the window should focus that pane's tab.
    var onFocusRequest: ((UUID) -> Void)?
    /// A divider was let go of, with the split's new shares.
    var onFractionsChange: ((UUID, [Double]) -> Void)?

    private(set) var splitID: UUID?
    private(set) var focusedTabID: UUID?
    private(set) var layoutModel = SplitLayout(
        axis: .horizontal,
        fractions: [],
        dividerThickness: Tokens.Metric.hairline,
        minimumPaneLength: SplitContentView.minimumPaneLength
    )
    private(set) var panes: [SplitPaneView] = []
    private var dividers: [SplitDividerView] = []
    private var clickMonitor: Any?

    /// ponytail: unmeasured. The narrowest a pane can be and still hold its bar's
    /// controls; the pane bar's own narrowest legible width should replace it.
    static let minimumPaneLength: CGFloat = 320

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - What it shows

    /// Puts `pages` in the split's panes, in its order, with `focused` wearing the cue.
    /// Pages are taken from wherever they are, since a tab's web view goes where it is shown.
    func show(_ split: Split, pages: [UUID: NSView], focused: UUID) {
        splitID = split.id
        layoutModel.axis = split.axis
        layoutModel.fractions = split.fractions
        syncPaneCount(split.tabIDs.count)
        for (pane, tabID) in zip(panes, split.tabIDs) {
            pane.tabID = tabID
            pane.setPage(pages[tabID])
        }
        setFocus(focused)
        needsLayout = true
    }

    /// The slot above `tabID`'s pane. Nil takes the bar away and gives the page its height.
    func setBar(_ bar: NSView?, forPane tabID: UUID) {
        panes.first { $0.tabID == tabID }?.setBar(bar)
    }

    func barSlot(forPane tabID: UUID) -> NSView? {
        panes.first { $0.tabID == tabID }?.barSlot
    }

    private func syncPaneCount(_ count: Int) {
        while panes.count < count {
            let pane = SplitPaneView()
            // Under the dividers, whose grab strips overlap the panes' edges.
            addSubview(pane, positioned: .below, relativeTo: dividers.first)
            panes.append(pane)
        }
        while panes.count > count { panes.removeLast().removeFromSuperview() }
        while dividers.count < count - 1 {
            let divider = SplitDividerView()
            divider.index = dividers.count
            divider.owner = self
            addSubview(divider)
            dividers.append(divider)
        }
        while dividers.count > max(count - 1, 0) { dividers.removeLast().removeFromSuperview() }
    }

    private func setFocus(_ tabID: UUID) {
        let changed = focusedTabID != nil && focusedTabID != tabID
        focusedTabID = tabID
        for pane in panes { pane.setFocused(pane.tabID == tabID, animated: changed) }
    }

    // MARK: - Layout

    override func layout() {
        super.layout()
        applyFrames()
    }

    private func applyFrames() {
        let frames = layoutModel.frames(in: bounds)
        Tokens.Motion.immediately {
            for (pane, frame) in zip(panes, frames.panes) { pane.frame = frame }
            for (divider, frame) in zip(dividers, frames.dividers) { divider.lineFrame = frame }
        }
    }

    // MARK: - Dragging a divider

    private var dragStart: (fractions: [Double], point: CGFloat)?

    fileprivate func beginDrag(at point: NSPoint) {
        dragStart = (layoutModel.fractions, along(point))
    }

    fileprivate func drag(divider index: Int, to point: NSPoint) {
        guard let start = dragStart else { return }
        var from = layoutModel
        from.fractions = start.fractions
        layoutModel.fractions = from.fractions(draggingDivider: index, by: along(point) - start.point, in: bounds)
        applyFrames()
    }

    fileprivate func endDrag() {
        guard dragStart != nil else { return }
        dragStart = nil
        if let splitID { onFractionsChange?(splitID, layoutModel.fractions) }
    }

    /// Double-click: even panes, on §6's divider snap.
    fileprivate func evenOut() {
        guard let splitID, layoutModel.fractions.count > 1 else { return }
        let count = Double(layoutModel.fractions.count)
        layoutModel.fractions = Array(repeating: 1 / count, count: layoutModel.fractions.count)
        let frames = layoutModel.frames(in: bounds)
        Tokens.Motion.animate(Tokens.Motion.splitDividerSnap) { context in
            context.allowsImplicitAnimation = true
            for (pane, frame) in zip(panes, frames.panes) { pane.frame = frame }
            for (divider, frame) in zip(dividers, frames.dividers) { divider.lineFrame = frame }
        }
        onFractionsChange?(splitID, layoutModel.fractions)
    }

    private func along(_ point: NSPoint) -> CGFloat {
        layoutModel.axis == .horizontal ? point.x : point.y
    }

    // MARK: - Focus from a click

    /// A click anywhere in a pane focuses it. A local monitor rather than `mouseDown`,
    /// because the page takes the click and never passes it up; the event goes on to the
    /// page unchanged. Scrolling is not watched, so scrolling the other pane leaves focus.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        guard window != nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            self?.focusPane(under: event)
            return event
        }
    }

    func focusPane(under event: NSEvent) {
        guard event.window === window, !isHiddenOrHasHiddenAncestor else { return }
        let point = convert(event.locationInWindow, from: nil)
        // The topmost view under the click must be inside this split: a panel or bar
        // floating over the card is not a click on the page under it.
        guard let hit = window?.contentView?.hitTest(event.locationInWindow),
              hit.isDescendant(of: self), !(hit is SplitDividerView) else { return }
        guard let pane = panes.first(where: { $0.frame.contains(point) }), let tabID = pane.tabID,
              tabID != focusedTabID else { return }
        onFocusRequest?(tabID)
    }
}

// MARK: - A pane

/// One pane: the bar slot over the page, and the focus cue over both.
@MainActor
final class SplitPaneView: NSView {

    var tabID: UUID?
    /// Where `PaneBar` goes. Empty, it takes no height.
    let barSlot = NSView()
    private let pageHolder = NSView()
    private let ring = SplitFocusRing()
    private weak var page: NSView?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        addSubview(pageHolder)
        addSubview(barSlot)
        addSubview(ring)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// ponytail: the bar's height is `PaneBar.height` once that view lands; the page
    /// bar's band is the height the pane bar track has settled on.
    private var barHeight: CGFloat { barSlot.subviews.isEmpty ? 0 : Tokens.Metric.pageBar }

    func setPage(_ view: NSView?) {
        if page !== view, page?.superview === pageHolder { page?.removeFromSuperview() }
        page = view
        guard let view else { return }
        if view.superview !== pageHolder {
            view.removeFromSuperview()
            pageHolder.addSubview(view)
        }
        // The card pins a lone page with constraints and tells WebKit how much of it
        // the page bar covers. Here the page is framed, and nothing covers it.
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = [.width, .height]
        view.frame = pageHolder.bounds
        if let web = view as? WKWebView, web.obscuredContentInsets.top != 0 {
            var insets = web.obscuredContentInsets
            insets.top = 0
            web.obscuredContentInsets = insets
        }
    }

    func setBar(_ bar: NSView?) {
        barSlot.subviews.forEach { $0.removeFromSuperview() }
        if let bar {
            bar.frame = barSlot.bounds
            bar.autoresizingMask = [.width, .height]
            barSlot.addSubview(bar)
        }
        needsLayout = true
    }

    func setFocused(_ focused: Bool, animated: Bool) {
        ring.setShown(focused, animated: animated)
    }

    override func layout() {
        super.layout()
        Tokens.Motion.immediately {
            barSlot.frame = NSRect(x: 0, y: 0, width: bounds.width, height: barHeight)
            pageHolder.frame = NSRect(x: 0, y: barHeight, width: bounds.width, height: bounds.height - barHeight)
            page?.frame = pageHolder.bounds
            ring.frame = bounds
        }
    }
}

// MARK: - The focus cue

/// The focused pane's hairline ring, cross-faded as focus moves. Clicks go through it.
@MainActor
final class SplitFocusRing: NSView {

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.borderWidth = Tokens.Metric.hairline
        alphaValue = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        layer?.borderColor = Tokens.Line.border.cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    func setShown(_ shown: Bool, animated: Bool) {
        let target: CGFloat = shown ? 1 : 0
        guard animated else { return Tokens.Motion.immediately { alphaValue = target } }
        Tokens.Motion.animate(Tokens.Motion.controlHover) { _ in animator().alphaValue = target }
    }
}

// MARK: - The divider

/// A hairline between two panes, with a grab strip wider than the line. Drags resize live;
/// a double-click evens the panes out.
@MainActor
final class SplitDividerView: NSView {

    var index = 0
    weak var owner: SplitContentView?
    /// A sublayer rather than a subview, so a click on the line is a click on the strip.
    private let line = CALayer()

    /// The drawn line's frame in the split. The view itself is the wider grab strip.
    var lineFrame: NSRect = .zero {
        didSet {
            frame = hitFrame(for: lineFrame)
            needsLayout = true
            window?.invalidateCursorRects(for: self)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(line)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var isHorizontal: Bool { owner?.layoutModel.axis != .vertical }

    func hitFrame(for line: NSRect) -> NSRect {
        let grow = (Tokens.Metric.resizeHandleHitWidth - Tokens.Metric.hairline) / 2
        return isHorizontal ? line.insetBy(dx: -grow, dy: 0) : line.insetBy(dx: 0, dy: -grow)
    }

    override func layout() {
        super.layout()
        Tokens.Motion.immediately {
            line.frame = convert(lineFrame, from: superview)
            effectiveAppearance.performAsCurrentDrawingAppearance {
                line.backgroundColor = Tokens.Line.hairline.cgColor
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: isHorizontal ? .columnResize : .rowResize)
    }

    override func mouseDown(with event: NSEvent) {
        guard let owner else { return }
        if event.clickCount == 2 { return owner.evenOut() }
        owner.beginDrag(at: owner.convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let owner else { return }
        owner.drag(divider: index, to: owner.convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        owner?.endDrag()
    }
}
