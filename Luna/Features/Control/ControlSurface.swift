//
//  ControlSurface.swift
//  Luna
//
//  Luna Control's layer over the page (docs/LUNA-CONTROL.md): the question an
//  agent is waiting on, dropping from the top edge of whatever page is in
//  front; a pill per agent session at work, in the corner the user dragged
//  them to, with Take Over on the one acting on the page in front
//  (`ControlActivityPill`); the agent's pointer where it last acted; the
//  page toasts (`PageToast`), which drop from the same edge; and §18.1's find field in
//  the top trailing corner (`FindBarView`). One view in the
//  content card, above the page and under §3.2b's bar, so it is over every
//  tab without belonging to any of them.
//

import AppKit

@MainActor
final class ControlSurfaceView: NSView {

    /// The pill's Take Over or Hand Back.
    var onToggleWorking: (() -> Void)?
    /// A pill was picked up to be dragged: the list standing on it goes.
    var onPillPickedUp: (() -> Void)?

    /// How much of the card's top §3.2b's bar covers: the sheet drops from
    /// under it.
    var topInset: CGFloat = 0 {
        didSet {
            guard topInset != oldValue else { return }
            if findBar != nil { findBarTop?.constant = findBarTopConstant(shown: true) }
            stackActivityPills()
            guard let sheet, sliding == 0 else { return }
            sheetTop?.constant = topConstant(for: sheet, shown: true)
        }
    }

    /// The colour of the page in front (`TabState.pageBackground`), which the
    /// layer takes its appearance from, as §3.2b's bar does: glass composites
    /// what is behind the window, not the page, so a dark app's white text on
    /// it vanished into a white site. Over a white page the sheet and the
    /// pills are light glass with dark text.
    func setPageColour(_ colour: NSColor?) {
        takeAppearance(fromPage: colour)
    }

    private(set) var sheet: NSView?
    /// The sheet's top edge, which is what slides. It is held centred by
    /// constraints rather than placed by frame, as the pills are held to
    /// their corner: a frame set once from `bounds` has to be recomputed on
    /// every resize, and the views inside are laid out by constraints that a
    /// zero-sized start put in conflict with the frame.
    private var sheetTop: NSLayoutConstraint?
    private var sliding = 0
    /// The page toast on screen, its top edge, and the timer that sends it
    /// back up (`ControlSurfaceView+Toast`).
    var toast: PageToastView?
    var toastTop: NSLayoutConstraint?
    var toastDismissal: Task<Void, Never>?
    /// When the toast that is down goes back up, unless the pointer holds it.
    var toastDeadline: Date?
    /// §18.1's find field, and its top edge (`ControlSurfaceView+Find`).
    var findBar: FindBarView?
    var findBarTop: NSLayoutConstraint?
    /// Each agent session's newest call, stacked from `pillCorner`, the one
    /// in the corner first (`ControlSurfaceView+Activity`).
    var activityPills: [ControlActivityPill] = []
    /// The pill the pointer is dragging, which the stack leaves where it is.
    var draggedPill: ControlActivityPill?
    private let pointer = ControlAgentPointer()

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        pointer.alphaValue = 0
        addSubview(pointer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    /// A narrower page can bring the question or a toast over a pill in a
    /// top corner.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        stackActivityPills(animated: false)
    }

    /// Only the sheet, the toast, the find field and the pills take the
    /// pointer; the page gets the rest.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === self || hit === pointer || hit?.isDescendant(of: pointer) == true { return nil }
        return hit
    }

    // MARK: - The question

    /// Shows `view`, sized already, dropping from the top edge; nil sends the
    /// one showing back up. A view replacing another takes its place without
    /// a second drop: it is the next question, not a new arrival.
    func showSheet(_ view: NSView?) {
        let old = sheet
        let oldTop = sheetTop
        sheet = view
        sheetTop = nil
        if let old {
            if view == nil, let oldTop {
                slide(old, along: oldTop, shown: false) { old.removeFromSuperview() }
            } else {
                old.removeFromSuperview()
            }
        }
        guard let view else { return stackActivityPills() }
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        let top = view.topAnchor.constraint(equalTo: topAnchor, constant: topConstant(for: view, shown: old != nil))
        sheetTop = top
        NSLayoutConstraint.activate([view.centerXAnchor.constraint(equalTo: centerXAnchor), top])
        Tokens.Motion.immediately { layoutSubtreeIfNeeded() }
        if old == nil { slide(view, along: top, shown: true) }
        stackActivityPills()
    }

    /// Running up under the bar by its own corner so only its lower corners
    /// show; hidden, wholly above the bar's lower edge.
    private func topConstant(for view: NSView, shown: Bool) -> CGFloat {
        shown ? topInset - ControlApprovalCardView.hiddenTop : topInset - view.fittingSize.height
    }

    private func slide(
        _ view: NSView, along top: NSLayoutConstraint, shown: Bool, then done: (@MainActor () -> Void)? = nil
    ) {
        sliding += 1
        let target = topConstant(for: view, shown: shown)
        Tokens.Motion.animate(Tokens.Motion.agentSheet) { _ in
            top.animator().constant = target
        } completion: { [weak self] in
            MainActor.assumeIsolated {
                done?()
                self?.slideEnded()
            }
        }
    }

    /// The bar may have moved while the sheet was on its way.
    private func slideEnded() {
        sliding -= 1
        guard sliding == 0, let sheet, let sheetTop else { return }
        sheetTop.constant = topConstant(for: sheet, shown: true)
        stackActivityPills()
    }

    // MARK: - The agent's pointer

    /// Moves the agent's pointer to `point`, in this view's coordinates,
    /// gliding from where it last was.
    /// - Parameter clicks: the call presses there, and the ripple shows it
    ///   landing once the pointer has arrived.
    func point(at point: NSPoint, client: String, tint: NSColor, clicks: Bool = false) {
        pointer.configure(agent: client, tint: tint)
        let origin = NSPoint(x: point.x - ControlAgentPointer.tip.x, y: point.y - ControlAgentPointer.tip.y)
        guard pointer.alphaValue > 0, !Tokens.Motion.reduceMotion else {
            pointer.setFrameOrigin(origin)
            addSubview(pointer, positioned: .below, relativeTo: activityPills.first ?? sheet)
            if clicks { pointer.pulse() }
            return fade(pointer, in: true)
        }
        Tokens.Motion.animate(Tokens.Motion.agentSheet) { _ in
            pointer.animator().setFrameOrigin(origin)
        } completion: { [weak self] in
            MainActor.assumeIsolated { if clicks { self?.pointer.pulse() } }
        }
    }

    /// No agent is on the page in front, so its pointer has nothing to point at.
    func hidePointer() {
        guard pointer.alphaValue > 0 else { return }
        fade(pointer, in: false)
    }

    private func fade(_ view: NSView, in shown: Bool, then done: (@MainActor () -> Void)? = nil) {
        Tokens.Motion.animate(Tokens.Motion.agentSheet) { _ in
            view.animator().alphaValue = shown ? 1 : 0
        } completion: {
            MainActor.assumeIsolated { done?() }
        }
    }
}

extension NSView {
    /// Holds a glass backing to its host's edges by constraints. A host that
    /// starts at `.zero` and is then sized left the backing's autoresizing at
    /// twice the host's size, reaching off its right and bottom edges: the
    /// Luna Control sheet looked twice as wide as its text and off centre.
    func pinToEdges() {
        guard let superview else { return }
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: superview.leadingAnchor),
            trailingAnchor.constraint(equalTo: superview.trailingAnchor),
            topAnchor.constraint(equalTo: superview.topAnchor),
            bottomAnchor.constraint(equalTo: superview.bottomAnchor)
        ])
    }
}
