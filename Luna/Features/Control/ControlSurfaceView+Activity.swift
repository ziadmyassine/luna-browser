//
//  ControlSurfaceView+Activity.swift
//  Luna
//
//  Where the activity pills stand on the layer over the page: stacked from
//  one corner, which the user picks by dragging a pill and letting it go
//  nearer that corner. One corner for every window, kept across launches.
//

import AppKit

/// The corner of the page the activity pills stack from.
enum ControlPillCorner: String, CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    var isTop: Bool { self == .topLeading || self == .topTrailing }
    var isLeading: Bool { self == .topLeading || self == .bottomLeading }

    static let defaultsKey = "control.pillCorner"

    /// Where a pill dropped with its centre at `point` lands, in a layer of
    /// `size` that counts down from the top.
    init(nearest point: NSPoint, in size: NSSize) {
        switch (point.y < size.height / 2, point.x < size.width / 2) {
        case (true, true): self = .topLeading
        case (true, false): self = .topTrailing
        case (false, true): self = .bottomLeading
        case (false, false): self = .bottomTrailing
        }
    }

    /// The page's foot, away from the reading line, until the user moves it.
    static var stored: ControlPillCorner {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .bottomTrailing }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}

extension ControlSurfaceView {

    var pillCorner: ControlPillCorner { ControlPillCorner.stored }

    /// A pill per entry of `shown`, the first in the corner, each fading in
    /// and out. Empty takes them all away.
    func showActivity(_ shown: [ControlActivity.Shown], onOpen: @escaping (String, NSView) -> Void) {
        let wanted = Set(shown.map(\.agent))
        for pill in activityPills where !wanted.contains(pill.agent ?? "") {
            if draggedPill === pill { draggedPill = nil }
            Tokens.Motion.animate(Tokens.Motion.agentSheet) { _ in
                pill.animator().alphaValue = 0
            } completion: {
                MainActor.assumeIsolated { pill.removeFromSuperview() }
            }
        }
        let kept = Dictionary(
            activityPills.compactMap { pill in pill.agent.map { ($0, pill) } }, uniquingKeysWith: { first, _ in first }
        )
        activityPills = shown.enumerated().map { index, item in
            let pill = kept[item.agent] ?? makeActivityPill(at: index)
            pill.onActivate = { [weak pill] in pill.map { onOpen(item.agent, $0) } }
            pill.takeOver.onActivate = { [weak self] in self?.onToggleWorking?() }
            if pill.shown != item {
                pill.configure(item)
            }
            return pill
        }
        stackActivityPills()
    }

    /// The first pill in the corner, a gap between each. A pill whose place
    /// changed slides there: the one before it went, or something dropped
    /// from the top into its column, which are states, not resizes.
    func stackActivityPills(animated: Bool = true) {
        let corner = pillCorner
        var moved = false
        for (index, pill) in activityPills.enumerated() where pill !== draggedPill {
            if pill.placement?.corner != corner { place(pill, in: corner) }
            guard let placement = pill.placement else { continue }
            let target = Self.pillOffset(at: index, in: corner, below: topClearance(for: corner))
            if placement.x.constant != target.x || placement.y.constant != target.y {
                placement.x.constant = target.x
                placement.y.constant = target.y
                moved = true
            }
            pill.opensDownward = corner.isTop
        }
        guard moved else { return }
        guard animated else { return Tokens.Motion.immediately { layoutSubtreeIfNeeded() } }
        Tokens.Motion.animate(Tokens.Motion.agentSheet) { context in
            context.allowsImplicitAnimation = true
            layoutSubtreeIfNeeded()
        }
    }

    /// The constants that stand the pill `index` from `corner`, the top ones
    /// under `below`.
    private static func pillOffset(at index: Int, in corner: ControlPillCorner, below: CGFloat) -> CGPoint {
        let gap = Tokens.Metric.chromeGapWide
        let step = CGFloat(index) * (Tokens.Agent.capsuleHeight + Tokens.Metric.chromeGap)
        return CGPoint(x: corner.isLeading ? gap : -gap, y: corner.isTop ? below + step : -gap - step)
    }

    /// Where a top corner's stack starts: a gap under the bar, and under
    /// whatever has dropped from the top into the pills' column — the find
    /// field, the question, a toast.
    private func topClearance(for corner: ControlPillCorner) -> CGFloat {
        let gap = Tokens.Metric.chromeGapWide
        var below = topInset + gap
        guard corner.isTop else { return below }
        let width = activityPills.map(\.fittingSize.width).max() ?? 0
        let column = corner.isLeading ? gap ... gap + width : bounds.width - gap - width ... bounds.width - gap
        func centred(_ width: CGFloat) -> ClosedRange<CGFloat> {
            bounds.midX - width / 2 ... bounds.midX + width / 2
        }
        if findBar != nil {
            let field = bounds.width - Tokens.Metric.pageBarInset - Tokens.Metric.findBarWidth ... bounds.width
            if field.overlaps(column) {
                below = max(below, findBarTopConstant(shown: true) + Tokens.Metric.capsuleHeight + Tokens.Metric.chromeGap)
            }
        }
        if let sheet, centred(sheet.fittingSize.width).overlaps(column) {
            below = max(below, topInset - ControlApprovalCardView.hiddenTop + sheet.fittingSize.height + Tokens.Metric.chromeGap)
        }
        if let toast, centred(toast.fittingSize.width).overlaps(column) {
            below = max(below, toastTopConstant(for: toast, shown: true) + toast.fittingSize.height + Tokens.Metric.chromeGap)
        }
        return below
    }

    /// Holds `pill` to `corner`'s edges where it stands now, so the move to
    /// its place in that corner is a slide rather than a jump.
    private func place(_ pill: ControlActivityPill, in corner: ControlPillCorner) {
        if let old = pill.placement { NSLayoutConstraint.deactivate([old.x, old.y]) }
        let frame = pill.frame
        let x = corner.isLeading
            ? pill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: frame.minX)
            : pill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: frame.maxX - bounds.width)
        let y = corner.isTop
            ? pill.topAnchor.constraint(equalTo: topAnchor, constant: frame.minY)
            : pill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: frame.maxY - bounds.height)
        NSLayoutConstraint.activate([x, y])
        pill.placement = (corner, x, y)
    }

    private func makeActivityPill(at index: Int) -> ControlActivityPill {
        let pill = ControlActivityPill()
        pill.alphaValue = 0
        addSubview(pill)
        let corner = pillCorner
        // Placed where it will stand before it fades in: it does not fly
        // from the corner to its place in the stack.
        let offset = Self.pillOffset(at: index, in: corner, below: topClearance(for: corner))
        let x = corner.isLeading
            ? pill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: offset.x)
            : pill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: offset.x)
        let y = corner.isTop
            ? pill.topAnchor.constraint(equalTo: topAnchor, constant: offset.y)
            : pill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: offset.y)
        NSLayoutConstraint.activate([x, y])
        pill.placement = (corner, x, y)
        pill.opensDownward = corner.isTop
        pill.onDrag = { [weak self] pill, delta in self?.drag(pill, by: delta) }
        pill.onDrop = { [weak self] pill in self?.drop(pill) }
        Tokens.Motion.immediately { layoutSubtreeIfNeeded() }
        Tokens.Motion.animate(Tokens.Motion.agentSheet) { _ in pill.animator().alphaValue = 1 }
        return pill
    }

    // MARK: - Dragging

    /// Follows the pointer, kept on the page and under the bar.
    private func drag(_ pill: ControlActivityPill, by delta: CGVector) {
        if draggedPill !== pill {
            draggedPill = pill
            onPillPickedUp?()
        }
        guard let placement = pill.placement else { return }
        let frame = pill.frame
        let x = min(max(frame.minX + delta.dx, 0), bounds.width - frame.width)
        let y = min(max(frame.minY + delta.dy, topInset), bounds.height - frame.height)
        placement.x.constant += x - frame.minX
        placement.y.constant += y - frame.minY
        Tokens.Motion.immediately { layoutSubtreeIfNeeded() }
    }

    /// Let go, the pill's corner is the nearest one to its centre, and the
    /// whole stack slides there.
    private func drop(_ pill: ControlActivityPill) {
        draggedPill = nil
        let corner = ControlPillCorner(nearest: NSPoint(x: pill.frame.midX, y: pill.frame.midY), in: bounds.size)
        ControlPillCorner.stored = corner
        stackActivityPills()
    }
}
