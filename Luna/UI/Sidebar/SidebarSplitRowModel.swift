//
//  SidebarSplitRowModel.swift
//  Luna
//
//  §10.3's split row as data: what each pane's segment draws, which one is
//  lit, and where the segments stand on the row's pill. No view, so the
//  answers are asserted in `Tests/Sidebar/SidebarSplitRowTests.swift`.
//

import AppKit

/// One split, as one sidebar row cut into a segment per pane.
struct SidebarSplitRowModel: Equatable {

    /// Phase 6's grid; the first release draws two.
    static let maxPanes = 4

    /// Each pane's tab, as a §3.4 row would draw it on its own.
    let panes: [SidebarRowContent]
    /// The pane that has the keyboard, clamped into `panes`.
    let focusedIndex: Int

    init(panes: [SidebarRowContent], focusedIndex: Int) {
        self.panes = Array(panes.prefix(Self.maxPanes))
        self.focusedIndex = min(max(focusedIndex, 0), max(self.panes.count - 1, 0))
    }

    /// A split inside a §3.4b folder steps in as a whole: the row takes the
    /// first pane's indent, and no segment steps in again.
    var indent: CGFloat { panes.first?.indent ?? 0 }
    var trailingInset: CGFloat { panes.first?.trailingInset ?? 0 }

    /// What each segment draws: a favicon and a title, with the pane's own
    /// loading and unread state. The trailing chips, the site settings glyph
    /// and a folder's chevron belong to a whole row, and half a row has no
    /// room for them beside a title it already shares the width with.
    var segments: [SidebarRowContent] {
        panes.map { pane in
            var segment = pane
            segment.trailing = .none
            segment.siteSettings = false
            segment.disclosure = nil
            segment.indent = 0
            segment.trailingInset = 0
            return segment
        }
    }

    /// Whether segment `index` takes §3.4's bright title. The selection pill
    /// covers the whole row, so the focused pane is marked inside it by ink
    /// alone: the selected row's own bright title, on the focused segment only.
    func isLit(_ index: Int, rowSelected: Bool) -> Bool {
        rowSelected && index == focusedIndex
    }

    // MARK: - Geometry

    /// The row's pill: the box `TabListController.pillBox(ofRow:)` draws the
    /// selection in, `rowPillHeight` tall and centred on the row.
    static func pillBox(inRow row: CGRect, indent: CGFloat, trailingInset: CGFloat) -> CGRect {
        let minX = row.minX + Tokens.Metric.rowInset + indent
        let maxX = row.maxX - Tokens.Metric.rowInset - trailingInset
        return CGRect(
            x: minX,
            y: row.midY - Tokens.Metric.rowPillHeight / 2,
            width: max(maxX - minX, 0),
            height: Tokens.Metric.rowPillHeight
        )
    }

    /// The pill cut into `count` equal parts, leading to trailing. Equal
    /// rather than by title length: the cut is where the panes divide, and
    /// a cut that moved as a page renamed itself would read as a resize.
    static func segmentBoxes(inPill pill: CGRect, count: Int) -> [CGRect] {
        guard count > 0 else { return [] }
        let width = pill.width / CGFloat(count)
        return (0..<count).map { index in
            CGRect(x: pill.minX + CGFloat(index) * width, y: pill.minY, width: width, height: pill.height)
        }
    }

    /// The pane a press at `x` means. A press in the row's inset, outside
    /// the pill, means the nearer end's pane, because the table selects the
    /// row there all the same.
    static func paneIndex(atX x: CGFloat, inPill pill: CGRect, count: Int) -> Int? {
        guard count > 0, pill.width > 0 else { return nil }
        let index = Int(((x - pill.minX) / (pill.width / CGFloat(count))).rounded(.down))
        return min(max(index, 0), count - 1)
    }
}
