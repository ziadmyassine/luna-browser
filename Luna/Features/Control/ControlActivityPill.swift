//
//  ControlActivityPill.swift
//  Luna
//
//  Luna Control's one marker over the page: an agent session's newest call,
//  in the corner the user dragged it to, while it works. Its app's icon, the
//  session's name, the call in words, and a chevron that opens the session's
//  list (`ControlActivityController`); while the session acts on the page in
//  front, Take Over, or Hand Back while the user drives. Two sessions at work
//  stack from the corner (`ControlSurfaceView+Activity`).
//

import AppKit

@MainActor
final class ControlActivityPill: NSButton {

    var onActivate: (() -> Void)?
    /// The pointer moved the pill by this much, in its superview's points.
    var onDrag: ((ControlActivityPill, CGVector) -> Void)?
    /// The pointer let a dragged pill go.
    var onDrop: ((ControlActivityPill) -> Void)?

    /// The folder's rim: the app's colour, and its spark while the agent
    /// works, so the pill reads as the same agent at the same work.
    private let rim = RowPillView(role: .folder)
    private let wash = NSView()
    private let icon = NSImageView()
    /// Which session: two pills of one app are otherwise the same pill.
    private let name = NSTextField(labelWithString: "")
    private let label = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private let row = NSStackView()
    let takeOver = ControlTakeOverButton()
    private(set) var shown: ControlActivity.Shown?
    var entry: ControlActivity.Entry? { shown?.entry }
    var agent: String? { shown?.agent }
    var isWorking: Bool { rim.isWorking }
    /// Its place in the stack, set by `ControlSurfaceView.stackActivityPills`.
    var placement: (corner: ControlPillCorner, x: NSLayoutConstraint, y: NSLayoutConstraint)?

    /// The list opens downward from a pill in a top corner.
    var opensDownward = false {
        didSet { if opensDownward != oldValue { refreshChevron() } }
    }

    private var isHovering = false {
        didSet { if isHovering != oldValue { refreshWash() } }
    }
    private(set) var isPressed = false {
        didSet {
            guard isPressed != oldValue else { return }
            refreshWash()
            swell(isPressed)
        }
    }

    /// The gap round Take Over, which is also the difference between its
    /// corner and the pill's.
    private static var inset: CGFloat { (Tokens.Agent.capsuleHeight - SettingsMetrics.controlHeight) / 2 }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isBordered = false
        title = ""
        target = self
        action = #selector(fire)
        translatesAutoresizingMaskIntoConstraints = false
        let height = Tokens.Agent.capsuleHeight
        Glass.apply(.popover, to: self, cornerRadius: height / 2).pinToEdges()
        layer.map { Tokens.Shadow.popover.apply(to: $0, in: effectiveAppearance) }
        rim.cornerRadius = height / 2
        rim.autoresizingMask = [.width, .height]
        addSubview(rim)
        wash.wantsLayer = true
        wash.layer?.cornerRadius = height / 2
        wash.layer?.cornerCurve = .continuous
        addSubview(wash)
        wash.pinToEdges()
        buildRow(height: height)
        // The pill is the material, so the pill is what swells.
        takeOver.onPressChange = { [weak self] pressed in self?.swell(pressed) }
        takeOver.isHidden = true
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    private func buildRow(height: CGFloat) {
        icon.imageScaling = .scaleProportionallyUpOrDown
        label.font = Tokens.TypeScale.settingsRow
        label.textColor = Tokens.Text.primary
        label.lineBreakMode = .byTruncatingTail
        name.font = Tokens.TypeScale.settingsRow
        name.textColor = Tokens.Text.secondary
        name.lineBreakMode = .byTruncatingTail
        chevron.contentTintColor = Tokens.Text.secondary
        refreshChevron()
        takeOver.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.setViews([icon, name, label, chevron, takeOver], in: .leading)
        row.orientation = .horizontal
        row.spacing = Tokens.Metric.chromeGap
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 0, left: height / 3, bottom: 0, right: height / 3)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: Tokens.Metric.faviconSize),
            icon.heightAnchor.constraint(equalToConstant: Tokens.Metric.faviconSize),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: height),
            // No wider than the list it opens, which stands on it.
            widthAnchor.constraint(lessThanOrEqualToConstant: Tokens.Metric.historyPanel.width)
        ])
    }

    private func refreshChevron() {
        let size = NSImage.SymbolConfiguration(pointSize: label.font?.pointSize ?? 13, weight: .semibold)
        chevron.image = NSImage(systemSymbolName: opensDownward ? "chevron.down" : "chevron.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(size)
    }

    func configure(_ shown: ControlActivity.Shown) {
        let entry = shown.entry
        let paused = shown.front == .paused
        rim.tint = Tokens.Agent.tint(forApp: entry.appID)
        rim.isWorking = shown.working && !paused
        self.shown = shown
        // Paused is the user at the wheel: the rover's face, and the way to
        // give the wheel back, with the keys that do it.
        icon.image = paused ? AgentGlyph.image(pointSize: Tokens.Metric.faviconSize)
            : entry.appID.flatMap(ControlAppIcon.image(for:))
            ?? NSImage(systemSymbolName: BrowserSession.controlFolderSymbol, accessibilityDescription: nil)
        icon.contentTintColor = Tokens.Text.primary
        name.stringValue = shown.name
        label.stringValue = entry.title
        // Paused, the rover and Hand Back say who is driving; the call the
        // agent made before it was stopped is news no longer.
        label.isHidden = paused
        takeOver.isHidden = shown.front == nil
        // Under the width cap one of the two truncates first. Beside Take
        // Over it is the call: which session is being taken over is the
        // thing to know. Otherwise it is the name, the call being what
        // changes. Both stay above the row's hugging, or the pill sized
        // itself without them.
        let (keeps, yields) = shown.front == nil ? (label, name) : (name, label)
        keeps.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        yields.setContentCompressionResistancePriority(.defaultHigh - 1, for: .horizontal)
        takeOver.title = paused ? String(localized: "Hand Back") : String(localized: "Take Over")
        takeOver.shortcut = paused ? "⌘↩" : nil
        // Concentric with Take Over at the end; a third of the height round
        // the chevron, as at the leading end.
        row.edgeInsets.right = shown.front == nil ? Tokens.Agent.capsuleHeight / 3 : Self.inset
        watchHandBack(paused)
        let doing = paused ? String(localized: "You’re driving") : entry.title
        setAccessibilityLabel(String(localized: "\(shown.name): \(doing). Show all activity"))
    }

    @objc private func fire() { onActivate?() }

    /// The row inside sets the size. `NSButton`'s own, from an empty title
    /// and its bezel, measured 72 × 38 pt against a 36 pt capsule and
    /// squeezed the call out of the label.
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    /// The pill's own shape and nothing more: the corners of its frame,
    /// outside the round ends, are the page's. Take Over is the pill's too,
    /// so a drag can start on it; `mouseUp` sends its click on.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, !isHidden else { return nil }
        return contains(convert(point, from: superview)) ? self : nil
    }

    private func contains(_ local: NSPoint) -> Bool {
        let radius = bounds.height / 2
        return NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).contains(local)
    }

    /// Take Over is a subview of a button, which VoiceOver does not look
    /// inside by itself.
    override func accessibilityChildren() -> [Any]? {
        takeOver.isHidden ? super.accessibilityChildren() : (super.accessibilityChildren() ?? []) + [takeOver]
    }

    /// Glass at rest, §3.4's washes over it on the pointer and the press.
    private func refreshWash() {
        let colour = isPressed ? Tokens.Surface.selected : isHovering ? Tokens.Surface.hover : NSColor.clear
        effectiveAppearance.performAsCurrentDrawingAppearance {
            Tokens.Motion.wash(self.wash.layer, to: colour)
        }
    }

    private func swell(_ pressed: Bool) {
        pivotOnCentre()
        Tokens.Motion.swell(self, to: pressed ? Tokens.Motion.pressSwell : 1)
    }

    /// A backing layer scales from its corner, which in the page's corner
    /// pushed the swell off towards the window's edge. Moved to the centre,
    /// keeping the frame where it is, as `PopoutPanelView` moves its own.
    private func pivotOnCentre() {
        guard let layer, layer.anchorPoint != CGPoint(x: 0.5, y: 0.5) else { return }
        let frame = layer.frame
        Tokens.Motion.immediately {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: frame.midX, y: frame.midY)
        }
    }

    override func layout() {
        super.layout()
        Tokens.Motion.immediately { rim.frame = bounds }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer.map { Tokens.Shadow.popover.apply(to: $0, in: effectiveAppearance) }
        label.textColor = Tokens.Text.primary
        name.textColor = Tokens.Text.secondary
        refreshWash()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }

    override func mouseExited(with event: NSEvent) { isHovering = false }

    /// The keyboard's and VoiceOver's route in; the pointer's is `mouseDown`.
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        isPressed = flag && isEnabled
    }

    // MARK: - Press and drag

    /// Where the press went down and where the pointer last was, in the
    /// superview's points, and whether it went down on Take Over.
    private var press: (start: NSPoint, last: NSPoint, onTakeOver: Bool)?
    private(set) var isDragging = false

    /// Not `NSControl`'s tracking loop, which sends the click however far
    /// the pointer went: a press that moves past `dragThreshold` drags the
    /// pill, and only one that does not is a click.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let superview else { return }
        let point = superview.convert(event.locationInWindow, from: nil)
        let onTakeOver = !takeOver.isHidden && takeOver.bounds.contains(takeOver.convert(event.locationInWindow, from: nil))
        press = (point, point, onTakeOver)
        isDragging = false
        if onTakeOver { takeOver.highlight(true) } else { isPressed = true }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview, let current = press else { return }
        let point = superview.convert(event.locationInWindow, from: nil)
        if !isDragging {
            guard abs(point.x - current.start.x) >= Tokens.Metric.dragThreshold
                || abs(point.y - current.start.y) >= Tokens.Metric.dragThreshold else { return }
            isDragging = true
            // Picked up: the pill is what moves, so the pill holds the swell.
            if current.onTakeOver { takeOver.highlight(false) }
            isPressed = true
        }
        press?.last = point
        onDrag?(self, CGVector(dx: point.x - current.last.x, dy: point.y - current.last.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard let current = press else { return }
        press = nil
        defer { isDragging = false }
        if isDragging {
            isPressed = false
            onDrop?(self)
        } else if current.onTakeOver {
            takeOver.highlight(false)
            if takeOver.bounds.contains(takeOver.convert(event.locationInWindow, from: nil)) { takeOver.fire() }
        } else {
            isPressed = false
            if contains(convert(event.locationInWindow, from: nil)) { fire() }
        }
    }

    // MARK: - Hand Back's keys

    private var handBackMonitor: Any?

    /// `⌘↩` hands the page back while the user is driving, wherever the
    /// keyboard is in this window — the page has it, not the pill.
    private func watchHandBack(_ watching: Bool) {
        guard watching != (handBackMonitor != nil) else { return }
        if let handBackMonitor { NSEvent.removeMonitor(handBackMonitor) }
        handBackMonitor = nil
        guard watching else { return }
        handBackMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard let self, event.window === window, window != nil, modifiers == .command,
                  event.keyCode == 36 || event.keyCode == 76 else { return event }
            takeOver.fire()
            return nil
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { watchHandBack(false) }
    }
}
