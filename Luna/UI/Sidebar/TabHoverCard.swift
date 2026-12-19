//
//  TabHoverCard.swift
//  Luna
//
//  The card that stands beside the sidebar after the pointer rests on a tab's
//  row: the tab's title and site, when it goes to sleep and what it uses. The
//  approved mockup is option 3 of 2026-12-18.
//
//  Read-only: it takes no clicks, so a click on it reaches the page under it
//  and it needs no hover or press of its own. When it opens, moves and closes
//  is `TabListController+HoverCard.swift`.
//

import AppKit

/// §3.4's pop-out glass on a sheet that catches nothing, standing level with
/// the row's top a `historyPopoutGap` off the sidebar's edge.
@MainActor
final class TabHoverCard: PopoutPanelView {

    /// What the card says besides the row's own title and icon.
    struct Summary: Equatable {
        var host: String
        var status: String
        /// The bare figure, "640 MB". Nil for a tab that is asleep, or one
        /// whose process cannot be read yet.
        var memory: String?
        var isKeptAwake: Bool
    }

    private(set) var shownTabID: UUID?
    private let content = CardContent()

    var titleText: String { content.title.stringValue }
    var statusText: String { content.status.stringValue }

    init(frame frameRect: NSRect) {
        let size = CGSize(width: Tokens.Metric.tabCardWidth, height: CardContent.height(wrapping: false))
        super.init(frame: frameRect, size: size, edge: .below)
        catchesOutsideClicks = false
        content.frame = body.bounds
        content.autoresizingMask = [.width, .height]
        body.addSubview(content)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    override var minimumHeight: CGFloat { preferredSize.height }

    /// Nothing here is a target, the panel included.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ row: SidebarRowContent, summary: Summary, tab id: UUID) {
        shownTabID = id
        content.fill(row, summary: summary)
        preferredSize.height = CardContent.height(wrapping: content.statusWraps)
    }
}

/// The card's three lines, laid out by arithmetic from the row's metrics so
/// the favicon and the title stand where they do in the list.
@MainActor
private final class CardContent: NSView {

    let icon = NSImageView()
    let title = NSTextField(labelWithString: "")
    let host = NSTextField(labelWithString: "")
    let rule = NSView()
    let glyph = NSImageView()
    let status = NSTextField(labelWithString: "")
    let number = NSTextField(labelWithString: "")

    private var row: CGFloat { Tokens.Metric.rowHeight }
    private var pad: CGFloat { Tokens.Metric.panelInset }
    private var hostTop: CGFloat { pad + row - Tokens.Metric.tabCardHostLift }
    private var ruleTop: CGFloat { hostTop + row + Tokens.Metric.tabCardRuleGap }
    private var statusTop: CGFloat { ruleTop + Tokens.Metric.hairline + Tokens.Metric.tabCardRuleGap }

    /// The longest status, "Asleep because your Mac ran out of memory", is
    /// wider than the card's text column. It takes a second line rather than
    /// an ellipsis that would cut off the reason.
    private(set) var statusWraps = false

    /// One line of the row's type.
    private static var lineHeight: CGFloat {
        let font = Tokens.TypeScale.sidebarRow
        return ceil(font.ascender - font.descender + font.leading)
    }

    static func height(wrapping: Bool) -> CGFloat {
        let metric = Tokens.Metric.self
        return 2 * metric.panelInset + 3 * metric.rowHeight - metric.tabCardHostLift
            + 2 * metric.tabCardRuleGap + metric.hairline + (wrapping ? lineHeight : 0)
    }

    /// The cell's width, not `intrinsicContentSize`'s: that one is the text's
    /// alone, and the cell pads it, so a figure given exactly that lost its
    /// last letters (measured: 48 against 51.7 for "640 MB").
    private var figureWidth: CGFloat { number.isHidden ? 0 : ceil(number.cell?.cellSize.width ?? 0) }
    private var statusWidth: CGFloat {
        let metric = Tokens.Metric.self
        let gap = number.isHidden ? 0 : metric.rowTitleGap
        return Tokens.Metric.tabCardWidth - metric.rowTitleInset - metric.rowFaviconInset - figureWidth - gap
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        icon.imageScaling = .scaleProportionallyUpOrDown
        for label in [title, host, status, number] {
            label.font = Tokens.TypeScale.sidebarRow
            label.lineBreakMode = .byTruncatingTail
            label.cell?.usesSingleLineMode = true
            addSubview(label)
        }
        number.font = Tokens.TypeScale.tabCardNumber
        number.alignment = .right
        // Never shortened: the column is measured to fit it, and an ellipsis
        // in a figure turns "640 MB" into a different number.
        number.lineBreakMode = .byClipping
        rule.wantsLayer = true
        glyph.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: Tokens.TypeScale.sidebarRow.pointSize, weight: .regular)
        for view in [icon, rule, glyph] { addSubview(view) }
        applyInk()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its chrome in code; there is no nib to decode.")
    }

    override var isFlipped: Bool { true }

    func fill(_ content: SidebarRowContent, summary: TabHoverCard.Summary) {
        let symbol = NSImage(systemSymbolName: content.symbolName, accessibilityDescription: nil)
        icon.image = content.favicon ?? symbol
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: Tokens.Metric.faviconSize, weight: .regular)
        icon.contentTintColor = content.favicon == nil ? Tokens.Text.secondary : nil
        title.stringValue = content.title
        host.stringValue = summary.host
        status.stringValue = summary.status
        number.stringValue = summary.memory ?? ""
        number.isHidden = summary.memory == nil
        // Measured as one line, whatever the last tab's status needed.
        setStatusWraps(false)
        setStatusWraps(ceil(status.cell?.cellSize.width ?? 0) > statusWidth)
        glyph.image = NSImage(
            systemSymbolName: summary.isKeptAwake ? TabMenu.keepAwakeSymbol : "moon.zzz",
            accessibilityDescription: nil
        )
        needsLayout = true
    }

    private func setStatusWraps(_ wraps: Bool) {
        statusWraps = wraps
        status.maximumNumberOfLines = wraps ? 2 : 1
        status.cell?.usesSingleLineMode = !wraps
        status.cell?.wraps = wraps
        status.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
    }

    override func layout() {
        super.layout()
        Tokens.Motion.immediately { place() }
    }

    private func place() {
        let metric = Tokens.Metric.self
        let leading = metric.rowTitleInset
        let trailing = bounds.width - metric.rowFaviconInset
        let side = metric.faviconSize
        icon.frame = NSRect(x: metric.rowFaviconInset, y: pad + (row - side) / 2, width: side, height: side).pixelAligned
        place(title, top: pad, from: leading, to: trailing)
        place(host, top: hostTop, from: leading, to: trailing)
        rule.frame = NSRect(x: 0, y: ruleTop, width: bounds.width, height: metric.hairline)
        // The glyph and the figure stand on the status's first line.
        place(number, top: statusTop, from: trailing - figureWidth, to: trailing)
        glyph.frame = NSRect(x: metric.rowFaviconInset, y: statusTop + (row - side) / 2, width: side, height: side).pixelAligned
        let line = Self.lineHeight
        let lines: CGFloat = statusWraps ? 2 : 1
        status.frame = NSRect(
            x: leading, y: statusTop + (row - line) / 2, width: statusWidth, height: lines * line
        ).pixelAligned
    }

    /// A label centred in a row-high band starting at `top`.
    private func place(_ label: NSTextField, top: CGFloat, from minX: CGFloat, to maxX: CGFloat) {
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: minX, y: top + (row - height) / 2, width: max(maxX - minX, 0), height: height).pixelAligned
    }

    private func applyInk() {
        title.textColor = Tokens.Text.primary
        status.textColor = Tokens.Text.primary
        host.textColor = Tokens.Text.secondary
        number.textColor = Tokens.Text.secondary
        glyph.contentTintColor = Tokens.Text.secondary
        rule.layer?.backgroundColor = Tokens.Line.border.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyInk()
    }
}
