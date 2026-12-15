//
//  SidebarSplitRow.swift
//  Luna
//
//  §10.3: a split in the sidebar is one row cut into a segment per pane, each
//  a favicon and a title, with a hairline at each cut. The segments are
//  `SidebarRowView`s, so a pane's favicon, title, fade, shimmer and unread dot
//  are a tab row's own, at a tab row's metrics.
//
//  Like `SidebarRowView`, it draws no fill. The list's selection pill covers
//  the whole row and the focused pane is marked inside it by ink; the list's
//  hover pill stands on one segment (`hoverPillBox(forPane:)`). A list row is
//  not a button, so nothing here swells.
//

import AppKit

@MainActor
final class SidebarSplitRow: NSView {

    static let reuseIdentifier = NSUserInterfaceItemIdentifier("dev.novapps.luna.sidebar.splitRow")

    /// A press landed on pane `index`. Reported on the way down, before the
    /// press goes on to the table, so the pane is focused by the time the
    /// table selects the row.
    var onSelectPane: ((Int) -> Void)?
    /// The pointer moved onto pane `index`, or left the row (nil).
    var onHoverPane: ((Int?) -> Void)?

    var isSelected = false { didSet { if isSelected != oldValue { applyInk() } } }

    private(set) var model = SidebarSplitRowModel(panes: [], focusedIndex: 0)
    /// Internal, not private, for the tests.
    private(set) var segmentViews: [SidebarRowView] = []
    private(set) var separators: [NSView] = []
    private(set) var hoveredPane: Int?
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.reuseIdentifier
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    override var isFlipped: Bool { true }

    // MARK: - Content

    func configure(_ next: SidebarSplitRowModel) {
        guard next != model else { return }
        model = next
        let segments = next.segments
        while segmentViews.count > segments.count { segmentViews.removeLast().removeFromSuperview() }
        while segmentViews.count < segments.count {
            let view = SidebarRowView()
            // The row is the one element; a segment announcing itself as a
            // second cell inside it is a cell in a cell.
            view.setAccessibilityElement(false)
            addSubview(view)
            segmentViews.append(view)
        }
        let cuts = max(segments.count - 1, 0)
        while separators.count > cuts { separators.removeLast().removeFromSuperview() }
        while separators.count < cuts {
            let line = NSView()
            line.wantsLayer = true
            addSubview(line)
            separators.append(line)
        }
        for (view, segment) in zip(segmentViews, segments) { view.configure(segment) }
        setAccessibilityLabel(segments.map(\.title).joined(separator: ", "))
        applyInk()
        needsLayout = true
    }

    private func applyInk() {
        for (index, view) in segmentViews.enumerated() {
            view.isSelected = model.isLit(index, rowSelected: isSelected)
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for line in separators { line.layer?.backgroundColor = Tokens.Line.hairline.cgColor }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyInk()
    }

    /// §21.2: the list forwards Increase Contrast here, as it does to its rows.
    func accessibilityDisplayOptionsChanged() {
        segmentViews.forEach { $0.accessibilityDisplayOptionsChanged() }
        applyInk()
    }

    // MARK: - Geometry

    var pillBox: NSRect {
        SidebarSplitRowModel.pillBox(inRow: bounds, indent: model.indent, trailingInset: model.trailingInset)
    }

    var segmentPillBoxes: [NSRect] {
        SidebarSplitRowModel.segmentBoxes(inPill: pillBox, count: segmentViews.count)
    }

    /// Where the list's hover pill stands for pane `index`, in this row's
    /// coordinates.
    func hoverPillBox(forPane index: Int) -> NSRect {
        let boxes = segmentPillBoxes
        return boxes.indices.contains(index) ? boxes[index] : pillBox
    }

    /// The pane under `point`, in this row's coordinates.
    func paneIndex(at point: NSPoint) -> Int? {
        SidebarSplitRowModel.paneIndex(atX: point.x, inPill: pillBox, count: segmentViews.count)
    }

    override func layout() {
        super.layout()
        // Bounds-derived frames never animate — see `Motion.immediately`.
        Tokens.Motion.immediately { placeSegments() }
    }

    private func placeSegments() {
        let boxes = segmentPillBoxes
        // Each segment is a whole §3.4 row standing round its part of the
        // pill, `rowInset` out on either side, so its favicon and title keep
        // a tab's insets inside that part. Neighbours overlap by two insets;
        // `hitTest` keeps every press for the row, so that takes nothing.
        for (view, box) in zip(segmentViews, boxes) {
            view.frame = NSRect(
                x: box.minX - Tokens.Metric.rowInset,
                y: 0,
                width: box.width + 2 * Tokens.Metric.rowInset,
                height: bounds.height
            )
        }
        // As tall as the favicons either side, so the cut reads as a gap
        // between two sites rather than a wall across the pill.
        let length = Tokens.Metric.faviconSize
        for (line, box) in zip(separators, boxes) {
            line.frame = NSRect(
                x: box.maxX - Tokens.Metric.hairline / 2,
                y: bounds.midY - length / 2,
                width: Tokens.Metric.hairline,
                height: length
            ).pixelAligned
        }
    }

    // MARK: - Pointer

    /// Every press is the row's: a title under the pointer would otherwise
    /// take the click the table selects with. A segment has no chips to keep.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    /// The pane first, then on up the responder chain, which is how a plain
    /// `SidebarRowView` lets the press reach the table.
    override func mouseDown(with event: NSEvent) {
        if let index = paneIndex(at: convert(event.locationInWindow, from: nil)) { onSelectPane?(index) }
        super.mouseDown(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover(event) }
    override func mouseMoved(with event: NSEvent) { hover(event) }
    override func mouseExited(with event: NSEvent) { setHovered(nil) }

    private func hover(_ event: NSEvent) {
        setHovered(paneIndex(at: convert(event.locationInWindow, from: nil)))
    }

    private func setHovered(_ index: Int?) {
        guard index != hoveredPane else { return }
        hoveredPane = index
        for (offset, view) in segmentViews.enumerated() { view.isHovered = offset == index }
        onHoverPane?(index)
    }
}
