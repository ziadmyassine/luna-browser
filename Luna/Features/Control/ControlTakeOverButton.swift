//
//  ControlTakeOverButton.swift
//  Luna
//
//  Take Over and Hand Back, inside `ControlActivityPill`.
//

import AppKit

/// Take Over and Hand Back: a pill inside the activity pill, its corner the
/// outer one's less the gap round it, so the two curves run together. A
/// settings push button, a squarer plate with a hairline, read as a control
/// dropped in from another window. It has no glass of its own and hands its
/// press up to the activity pill, as the top bar's capsule items do.
@MainActor
final class ControlTakeOverButton: NSButton {

    var onActivate: (() -> Void)?
    var onPressChange: ((Bool) -> Void)?

    private var isHovering = false {
        didSet { if isHovering != oldValue { refreshFill() } }
    }
    private var isPressed = false {
        didSet {
            guard isPressed != oldValue else { return }
            refreshFill()
            onPressChange?(isPressed)
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        isBordered = false
        target = self
        action = #selector(fire)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: SettingsMetrics.controlHeight).isActive = true
        refreshFill()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    @objc func fire() { onActivate?() }

    /// The words alone. Kept apart from `attributedTitle`, whose string has
    /// the shortcut on the end: read back as the title, Take Over kept Hand
    /// Back's `⌘↩` after the agent was handed back.
    private var words = ""

    override var title: String {
        get { words }
        set {
            guard newValue != words else { return }
            words = newValue
            applyTitle()
        }
    }

    /// The keys that press it, set after the title in the secondary ink —
    /// Hand Back's `⌘↩`.
    var shortcut: String? {
        didSet { if shortcut != oldValue { applyTitle() } }
    }

    private func applyTitle() {
        let text = NSMutableAttributedString(string: words, attributes: [
            .font: Tokens.TypeScale.settingsRow,
            .foregroundColor: Tokens.Text.primary
        ])
        if let shortcut {
            text.append(NSAttributedString(string: "  " + shortcut, attributes: [
                .font: Tokens.TypeScale.settingsRow,
                .foregroundColor: Tokens.Text.secondary
            ]))
        }
        attributedTitle = text
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.width += 2 * SettingsMetrics.controlInset
        size.height = SettingsMetrics.controlHeight
        return size
    }

    override func layout() {
        super.layout()
        Tokens.Motion.immediately { layer?.cornerRadius = bounds.height / 2 }
    }

    /// Resting on §3.4's 6 %, so it reads as a button and not as more of the
    /// sentence beside it; the pointer and the press take it to 12 %.
    private func refreshFill() {
        let colour = isHovering || isPressed ? Tokens.Surface.selected : Tokens.Surface.hover
        effectiveAppearance.performAsCurrentDrawingAppearance {
            Tokens.Motion.wash(self.layer, to: colour)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTitle()
        refreshFill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }

    override func mouseExited(with event: NSEvent) { isHovering = false }

    /// Around `NSControl`'s tracking loop — see `TopBarButton.mouseDown`.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = true
        super.mouseDown(with: event)
        isPressed = false
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        isPressed = flag && isEnabled
    }
}
