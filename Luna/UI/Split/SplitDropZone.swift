//
//  SplitDropZone.swift
//  Luna
//
//  §10.2's first way into a split: a tab dragged from the sidebar onto the
//  page. The page's outer thirds are the four drop zones, each splitting
//  toward its own side; the middle third splits nothing. Pure geometry, so
//  the zones are asserted in `Tests/Split/` rather than found by dragging.
//

import BrowserKit
import CoreGraphics
import Foundation

enum SplitDropZone {

    /// The side of the page the dropped tab's pane takes.
    enum Edge: Equatable, Sendable {
        case left, right, top, bottom

        /// Left and right put the panes side by side, top and bottom stack them.
        var isHorizontal: Bool { self == .left || self == .right }

        var axis: Split.Axis { isHorizontal ? .horizontal : .vertical }

        /// Whether the dropped tab's pane comes first in reading order.
        var isFirst: Bool { self == .left || self == .top }
    }

    /// Where the placeholder stands for `edge`: the half of the page the
    /// dropped tab's pane will take.
    static func paneBox(for edge: Edge, in rect: CGRect, isFlipped: Bool = false) -> CGRect {
        let (width, height) = (rect.width / 2, rect.height / 2)
        // Unflipped, the top half is the one further from the origin.
        let topY = isFlipped ? rect.minY : rect.minY + height
        let bottomY = isFlipped ? rect.minY + height : rect.minY
        switch edge {
        case .left: return CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        case .right: return CGRect(x: rect.minX + width, y: rect.minY, width: width, height: rect.height)
        case .top: return CGRect(x: rect.minX, y: topY, width: rect.width, height: height)
        case .bottom: return CGRect(x: rect.minX, y: bottomY, width: rect.width, height: height)
        }
    }

    /// How long the pointer rests in one zone before its placeholder shows.
    ///
    /// Luna's one intent delay, `hoverPeekDelay`: the sidebar's peek and the
    /// §3.7 resize handle wait the same 0.10 s before answering a resting
    /// pointer. A drag passing through a zone on its way somewhere else is
    /// moving, and a zone change restarts the wait, so the placeholder does
    /// not flash under a tab being torn off into a window of its own.
    static let hoverDelay: TimeInterval = Tokens.Motion.hoverPeekDelay

    /// The zone under `point`, or nil in the middle third or off the page.
    ///
    /// A corner lies in two outer thirds; it goes to the nearer edge, measured
    /// as a fraction of the page's width or height, so a wide page does not
    /// hand its corners to its sides. A dead-even corner goes to the side,
    /// because side by side is the layout the first release has.
    ///
    /// - Parameter isFlipped: whether `rect`'s coordinates grow downward, as a
    ///   flipped `NSView`'s do. Unflipped, the top is `maxY`.
    static func zone(for point: CGPoint, in rect: CGRect, isFlipped: Bool = false) -> Edge? {
        guard rect.width > 0, rect.height > 0, rect.contains(point) else { return nil }
        let fx = (point.x - rect.minX) / rect.width
        let fy = (point.y - rect.minY) / rect.height
        let third: CGFloat = 1.0 / 3
        let side: (edge: Edge, depth: CGFloat)? = if fx < third {
            (.left, fx)
        } else if fx > 1 - third {
            (.right, 1 - fx)
        } else {
            nil
        }
        let nearOrigin: Edge = isFlipped ? .top : .bottom
        let farOrigin: Edge = isFlipped ? .bottom : .top
        let end: (edge: Edge, depth: CGFloat)? = if fy < third {
            (nearOrigin, fy)
        } else if fy > 1 - third {
            (farOrigin, 1 - fy)
        } else {
            nil
        }
        switch (side, end) {
        case let (side?, end?): return end.depth < side.depth ? end.edge : side.edge
        case let (side?, nil): return side.edge
        case let (nil, end?): return end.edge
        case (nil, nil): return nil
        }
    }
}
