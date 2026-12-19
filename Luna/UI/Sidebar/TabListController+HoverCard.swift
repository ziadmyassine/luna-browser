//
//  TabListController+HoverCard.swift
//  Luna
//
//  When the tab card (`TabHoverCard`) opens, moves and closes. It opens after
//  the pointer rests on a tab's row for `tabCardDelay`, then moves straight to
//  the next row the pointer is on, as tooltips do, without fading again. It
//  closes when the pointer leaves the list, on any click or key, and on a
//  scroll. Never for the selected tab, whose page is on screen, and never
//  during a drag.
//
//  Its lines are read when it opens or moves (`hoverCardSummary`); nothing in
//  it ticks.
//

import AppKit

extension TabListController {

    /// The tab a card would be about on `row`, or nil where there is none.
    func hoverCardTarget(forRow row: Int) -> UUID? {
        guard !isDragging, hoverCardSummary != nil, case let .tab(id)? = list[row], id != activeTabID else { return nil }
        return id
    }

    /// Called whenever the hovered row changes.
    func hoverCardFollow(_ row: Int?) {
        hoverRestTimer?.invalidate()
        hoverRestTimer = nil
        guard let row, hoverCardTarget(forRow: row) != nil else { return closeHoverCard() }
        if hoverCard != nil {
            moveHoverCard(to: row)
            return
        }
        let timer = Timer(timeInterval: Tokens.Motion.tabCardDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hoverRestElapsed() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverRestTimer = timer
    }

    /// The pointer has rested: put the card up beside the row it is on.
    func hoverRestElapsed() {
        hoverRestTimer = nil
        guard hoverCard == nil, let row = hoveredRow, let id = hoverCardTarget(forRow: row),
              let summary = hoverCardSummary?(id), let root = table.window?.contentView
        else { return }
        let card = TabHoverCard(frame: root.bounds)
        card.anchorRect = { [weak self, weak card] in
            guard let self, let card, let row = hoveredRow, row < table.numberOfRows else { return .zero }
            let rect = card.convert(table.rect(ofRow: row), from: table)
            // `.below` hangs the panel a gap under its anchor's bottom edge;
            // an anchor a gap above the row's top stands it level with the row.
            // A point tall, not zero: an empty anchor reads as none at all.
            let top = card.isFlipped ? rect.minY : rect.maxY
            return NSRect(x: rect.minX, y: top + Tokens.Metric.historyPopoutGap, width: rect.width, height: 1)
        }
        card.leadingEdge = { [weak self, weak card] in
            guard let self, let card else { return nil }
            return card.convert(scrollView.bounds, from: scrollView).maxX + Tokens.Metric.historyPopoutGap
        }
        root.addSubview(card)
        card.show(content(for: row), summary: summary, tab: id)
        hoverCard = card
        card.animateIn()
        hoverCardMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.closeHoverCard() }
            return event
        }
    }

    /// Straight to the next row, the same card, with fresh lines. The panel
    /// slides on the hover pill's clock, or jumps under Reduce Motion.
    private func moveHoverCard(to row: Int) {
        guard let card = hoverCard, let id = hoverCardTarget(forRow: row), let summary = hoverCardSummary?(id) else {
            return closeHoverCard()
        }
        card.show(content(for: row), summary: summary, tab: id)
        let from = card.body.frame
        card.needsLayout = true
        card.layoutSubtreeIfNeeded()
        let to = card.body.frame
        guard from != to, !Tokens.Motion.reduceMotion, let layer = card.body.layer else { return }
        let slide = CABasicAnimation(keyPath: "position.y")
        slide.fromValue = layer.position.y + from.minY - to.minY
        slide.toValue = layer.position.y
        slide.duration = Tokens.Motion.rowHover.duration
        slide.timingFunction = Tokens.Motion.rowHover.timingFunction
        layer.add(slide, forKey: "tabCardMove")
    }

    func closeHoverCard() {
        hoverRestTimer?.invalidate()
        hoverRestTimer = nil
        if let monitor = hoverCardMonitor { NSEvent.removeMonitor(monitor) }
        hoverCardMonitor = nil
        guard let card = hoverCard else { return }
        hoverCard = nil
        card.animateOut()
    }
}
