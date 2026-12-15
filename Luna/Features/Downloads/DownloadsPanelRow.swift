//
//  DownloadsPanelRow.swift
//  Luna
//
//  §5's downloads pop-out, row by row — and the list that holds them.
//
//  The shape is §6.4's history list, deliberately: one glass pill that moves
//  rather than a fill per row, `rowHeight` rows, a 16 pt icon, a title and a
//  quieter line under it. Two surfaces that both answer "what have I already
//  got" should not look like two designs.
//
//  Middle truncation is required, not stylistic (§5). A statement called
//  `97103328759-2026-01-01-2026-08-31.pdf` has to keep both ends: head
//  truncation destroys the account number, tail truncation destroys the
//  extension, and either leaves the user unable to tell which file landed.
//
//  Each row carries one trailing glyph and it is the useful one for that
//  row's state: Show in Finder for a file on disk, Pause for one running or
//  waiting, Resume for a paused one, Retry for one that failed. A row that
//  offered two would be offering one that does nothing.
//

import AppKit

@MainActor
final class DownloadsPanelListView: NSView {

    /// The row was chosen — click, or `↩` on the highlighted one.
    var onOpen: ((DownloadItem) -> Void)?
    var onReveal: ((DownloadItem) -> Void)?
    var onRetry: ((DownloadItem) -> Void)?
    var onPause: ((DownloadItem) -> Void)?

    private(set) var items: [DownloadItem] = []
    private var selectedID: UUID?

    private let rows = NSStackView()
    private let selection = Glass.backing(.control, cornerRadius: Tokens.Metric.rowCornerRadius)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        rows.orientation = .vertical
        rows.spacing = 0
        // `.width`, not `.leading`: the stack itself is the one width every row
        // has, so the list is a straight edge rather than a ragged one.
        rows.alignment = .width
        rows.distribution = .fill
        rows.translatesAutoresizingMaskIntoConstraints = false

        selection.isHidden = true
        addSubview(selection)
        addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: trailingAnchor),
            rows.topAnchor.constraint(equalTo: topAnchor),
            rows.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        setAccessibilityRole(.list)
        setAccessibilityLabel(String(localized: "Downloads"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    /// The list reads downwards, so it opens at the top. An unflipped view
    /// has its origin at the bottom, and that origin is where `NSScrollView`
    /// opens the document it is given — so the shelf came up showing its oldest
    /// end, and the newest download, which is the first row, was a scroll away
    /// off the top of the panel.
    override var isFlipped: Bool { true }

    // MARK: - Content

    /// Rows are rebuilt only when the list of downloads changes. Progress
    /// arrives on every KVO tick, several times a second per live download, and
    /// rebuilding the stack that often would throw away the pointer's hover and
    /// restart the selection pill's slide on every frame.
    func setItems(_ new: [DownloadItem]) {
        let changed = new.map(\.id) != items.map(\.id)
        items = new
        guard changed else { return refreshRows() }
        selectedID = new.first?.id
        rebuildRows()
        needsLayout = true
        applySelection(animated: false)
    }

    private func rebuildRows() {
        for view in rows.arrangedSubviews { view.removeFromSuperview() }
        for item in items {
            let row = DownloadsPanelRowView(item: item)
            row.onClick = { [weak self] in self?.activate(item) }
            row.onAction = { [weak self] in self?.performTrailingAction(on: item) }
            row.onHover = { [weak self] in self?.select(item.id, animated: true) }
            rows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        }
    }

    private func refreshRows() {
        for case let row as DownloadsPanelRowView in rows.arrangedSubviews { row.refresh() }
    }

    /// Clicking the row does the obvious thing for its state: open what is on
    /// disk, retry what is not. Anything else — a download still running — is
    /// not an invitation.
    private func activate(_ item: DownloadItem) {
        if item.isOnDisk {
            onOpen?(item)
        } else if item.canRetry {
            onRetry?(item)
        }
    }

    private func performTrailingAction(on item: DownloadItem) {
        if item.isOnDisk {
            onReveal?(item)
        } else if item.isLive {
            onPause?(item)
        } else if item.canRetry {
            onRetry?(item)
        }
    }

    // MARK: - Selection

    func select(_ id: UUID?, animated: Bool) {
        guard id != selectedID else { return }
        selectedID = id
        applySelection(animated: animated)
    }

    /// `↓` / `↑` from the panel's key handling. Clamped rather than wrapped: a
    /// list you can fall off the end of is a list you have to count.
    func move(by offset: Int) {
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedID } ?? 0
        let next = min(max(current + offset, 0), items.count - 1)
        select(items[next].id, animated: true)
    }

    func activateSelection() {
        guard let item = items.first(where: { $0.id == selectedID }) else { return }
        activate(item)
    }

    private func applySelection(animated: Bool) {
        for case let row as DownloadsPanelRowView in rows.arrangedSubviews {
            row.isSelected = row.item.id == selectedID
        }
        moveSelectionPill(animated: animated)
    }

    override func layout() {
        super.layout()
        moveSelectionPill(animated: false)
    }

    private func moveSelectionPill(animated: Bool) {
        guard let row = rows.arrangedSubviews
            .first(where: { ($0 as? DownloadsPanelRowView)?.item.id == selectedID })
        else {
            selection.isHidden = true
            return
        }
        // One width, one inset, taken from the list itself; only `y` and the
        // height come from the row. See `HistoryListView` for what a per-row
        // width did to the panel's own rounded edge.
        let frame = convert(row.frame, from: rows)
        let target = NSRect(
            x: bounds.minX + Tokens.Metric.rowInset,
            y: frame.minY,
            width: max(bounds.width - 2 * Tokens.Metric.rowInset, 0),
            height: frame.height
        )
        selection.isHidden = false
        guard animated, !Tokens.Motion.reduceMotion else {
            selection.frame = target
            return
        }
        Tokens.Motion.animate(Tokens.Motion.selectedRowMove) { context in
            context.allowsImplicitAnimation = true
            selection.animator().frame = target
        }
    }
}

// MARK: - One row

@MainActor
final class DownloadsPanelRowView: NSView {

    let item: DownloadItem

    var onClick: (() -> Void)?
    /// The trailing glyph: Show in Finder, Pause, Resume or Retry.
    var onAction: (() -> Void)?
    var onHover: (() -> Void)?

    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            applyTokens()
            setAccessibilitySelected(isSelected)
        }
    }

    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    let trailingGlyph = RowGlyphView()
    /// §5.0's read-out. Only a live download has one — a finished file is not
    /// at 100 %, it is done, and a full bar left lying under it is a control
    /// still saying something about work that is over.
    private let progress = DownloadProgressLine()

    init(item: DownloadItem) {
        self.item = item
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        icon.imageScaling = .scaleProportionallyUpOrDown
        name.lineBreakMode = .byTruncatingMiddle
        name.cell?.truncatesLastVisibleLine = true
        status.lineBreakMode = .byTruncatingTail
        trailingGlyph.onActivate = { [weak self] in self?.onAction?() }

        let text = NSStackView(views: [name, status])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 0
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [icon, text, NSView(), trailingGlyph])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = Tokens.Metric.rowIconGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        // Under the text it describes and across the same column, rather than
        // across the row: the bar belongs to this download, and one that ran
        // edge to edge would read as a divider between two rows.
        progress.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progress)

        NSLayoutConstraint.activate([
            // Two lines, so a row is taller than §3.4's single-line one.
            heightAnchor.constraint(equalToConstant: Tokens.Metric.rowHeight + Tokens.Metric.rowGap * 2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Tokens.Metric.chromeGapWide),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Tokens.Metric.chromeGapWide),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: Tokens.Metric.essentialsIcon),
            icon.heightAnchor.constraint(equalToConstant: Tokens.Metric.essentialsIcon),
            trailingGlyph.widthAnchor.constraint(equalToConstant: Tokens.Metric.rowTrailingChip.width),
            trailingGlyph.heightAnchor.constraint(equalToConstant: Tokens.Metric.rowTrailingChip.height),
            progress.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            progress.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Tokens.Metric.rowGap),
            progress.heightAnchor.constraint(equalToConstant: Tokens.Metric.loadLineHeight)
        ])

        refresh()
        // §21.2 / contract rule 4: Increase Contrast is not an appearance on
        // macOS 26.5, so every token colour is re-assigned when it flips.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    /// Re-reads the item. Called on every progress refresh, so it assigns and
    /// does nothing else — the icon is the item's cached one.
    func refresh() {
        icon.image = item.icon
        name.stringValue = item.filename
        status.stringValue = Self.status(of: item)
        // §21.1: the state is spelled out in words, not implied by a glyph.
        setAccessibilityLabel(item.accessibilityLabel)
        applyTrailingGlyph()
        applyProgress()
        applyTokens()
    }

    /// The bar, on every tick. A download that has not reported a fraction yet
    /// still gets its track — the row is already saying "downloading", and a
    /// line that appears a second later is the row changing shape while the
    /// user is reading it.
    private func applyProgress() {
        guard item.state == .inProgress else {
            progress.isHidden = true
            return
        }
        progress.isHidden = false
        progress.advance(to: item.progress?.fractionCompleted ?? 0)
    }

    private func applyTrailingGlyph() {
        let glyph: (symbol: String, label: String)? = if item.isOnDisk {
            ("folder", String(localized: "Show in Finder"))
        } else if item.state == .queued || (item.state == .inProgress && item.destination != nil) {
            ("pause", String(localized: "Pause"))
        } else if item.state == .paused, item.canRetry {
            ("play", String(localized: "Resume"))
        } else if item.canRetry {
            ("arrow.clockwise", String(localized: "Retry"))
        } else {
            // Not yet given a destination: there is nothing to pause.
            nil
        }
        trailingGlyph.isHidden = glyph == nil
        guard let glyph, glyph.label != trailingGlyph.accessibilityLabel() else { return }
        trailingGlyph.configure(symbolName: glyph.symbol, label: glyph.label, pointSize: Tokens.Metric.pillGlyphSize)
    }

    /// `ByteCountFormatter` is not cheap to build and the status line is
    /// rebuilt several times a second per live download.
    private static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        // The same unit at both ends of the sentence, or "900 KB of 1.1 MB"
        // needs arithmetic to read as progress.
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    /// The second line: what happened, in words.
    private static func status(of item: DownloadItem) -> String {
        switch item.state {
        case .finished:
            return item.destination?.deletingLastPathComponent().lastPathComponent ?? String(localized: "Finished")
        case .inProgress:
            guard let progress = item.progress else { return String(localized: "Downloading…") }
            // Bytes when there are bytes to give, a percentage otherwise.
            // "18.4 MB of 240 MB" is the sentence somebody waiting actually
            // wants — it says how long as well as how far — and a server that
            // sent no `Content-Length` leaves `totalUnitCount` at −1, where
            // the fraction is the only honest thing left to say.
            guard progress.totalUnitCount > 0 else {
                return String(localized: "Downloading… \(Int(progress.fractionCompleted * 100))%")
            }
            let done = Self.bytes.string(fromByteCount: progress.completedUnitCount)
            let total = Self.bytes.string(fromByteCount: progress.totalUnitCount)
            // Said before the user pauses, not after: these bytes are lost.
            guard item.isResumable else { return String(localized: "\(done) of \(total) · restarts if paused") }
            return String(localized: "\(done) of \(total)")
        case let .failed(reason):
            return reason.line
        case .queued:
            return String(localized: "Waiting for other downloads")
        case .cancelled:
            return String(localized: "Cancelled")
        case .paused:
            guard item.totalBytes > 0 else { return String(localized: "Paused") }
            let done = Self.bytes.string(fromByteCount: item.bytesReceived)
            let total = Self.bytes.string(fromByteCount: item.totalBytes)
            return String(localized: "Paused at \(done) of \(total)")
        }
    }

    @objc private func accessibilityDisplayOptionsChanged() {
        applyTokens()
    }

    private func applyTokens() {
        name.font = Tokens.TypeScale.sidebarRow
        status.font = Tokens.TypeScale.settingsCaption
        name.textColor = isSelected ? Tokens.Text.primary : Tokens.Text.secondary
        status.textColor = Tokens.Text.tertiary
        trailingGlyph.tint = isSelected ? Tokens.Text.primary : Tokens.Text.secondary
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTokens()
    }

    // MARK: - Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { onHover?() }

    // MARK: - Press, click and drag

    /// The press a click or a drag starts from. Kept rather than handed up:
    /// the pop-out's sheet dismisses on `mouseDown`, and letting a row's press
    /// walk up there would tear the panel down before the `mouseUp` meant to
    /// choose this row arrived.
    private var press: NSEvent?

    override func mouseDown(with event: NSEvent) {
        press = event
    }

    /// A press that travels past `dragThreshold` lifts the file at once, as
    /// Finder and Safari's list do; there is no hold first. A row with nothing
    /// on disk keeps the press as a click.
    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let from = convert(press.locationInWindow, from: nil)
        let to = convert(event.locationInWindow, from: nil)
        guard abs(to.x - from.x) >= Tokens.Metric.dragThreshold
            || abs(to.y - from.y) >= Tokens.Metric.dragThreshold,
            let dragged = draggingItem(at: from)
        else { return }
        // The drag session takes the `mouseUp`, so a drag never opens the file.
        self.press = nil
        beginDraggingSession(with: [dragged], event: press, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard press != nil else { return }
        press = nil
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick?()
    }

    /// The file as a drag carries it, its icon under the pointer at `point`,
    /// or nil when there is no file on disk to carry. A file URL is what
    /// Finder, Mail and a page's file input all take.
    func draggingItem(at point: NSPoint) -> NSDraggingItem? {
        guard item.isOnDisk, let file = item.destination else { return nil }
        let dragged = NSDraggingItem(pasteboardWriter: file as NSURL)
        let size = NSSize(width: Tokens.Metric.essentialsIcon, height: Tokens.Metric.essentialsIcon)
        let frame = NSRect(
            origin: NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2),
            size: size
        )
        dragged.setDraggingFrame(frame, contents: item.icon)
        return dragged
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}

// MARK: - NSDraggingSource

extension DownloadsPanelRowView: NSDraggingSource {

    /// A copy, inside Luna and out: a drop on the Desktop or into Mail must not
    /// take the file out from under the row, which would then point at nothing.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
