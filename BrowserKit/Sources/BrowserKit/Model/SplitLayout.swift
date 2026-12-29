import CoreGraphics
import Foundation

// §10.1's geometry: where a split's panes and dividers go. Pure arithmetic so it can be
// tested without a window; `SplitContentView` is its one caller.

/// A split's panes laid out along one axis, with a divider between each pair.
///
/// Positions grow along the axis: left to right, or for `.vertical` along increasing y,
/// which is top to bottom in the flipped view that draws it. Every edge lands on a whole
/// point, and the panes and dividers tile the bounds with no gap: boundaries are rounded
/// from the running total rather than pane by pane, so rounding never accumulates.
public struct SplitLayout: Sendable, Equatable {

    public var axis: Split.Axis
    /// One share per pane, as `Split.fractions` keeps them.
    public var fractions: [Double]
    public var dividerThickness: Double
    /// No pane is drawn shorter than this along the axis while the bounds have room for
    /// every pane at it. When they do not, the shares are drawn as they are.
    public var minimumPaneLength: Double

    public init(axis: Split.Axis, fractions: [Double], dividerThickness: Double, minimumPaneLength: Double) {
        self.axis = axis
        self.fractions = fractions
        self.dividerThickness = dividerThickness
        self.minimumPaneLength = minimumPaneLength
    }

    public struct Frames: Sendable, Equatable {
        public var panes: [CGRect]
        /// `dividers[i]` sits between `panes[i]` and `panes[i + 1]`.
        public var dividers: [CGRect]
    }

    public func frames(in bounds: CGRect) -> Frames {
        let lengths = paneLengths(in: bounds)
        var panes: [CGRect] = []
        var dividers: [CGRect] = []
        var position = start(of: bounds)
        var edge = 0.0
        var running = 0.0
        for (index, length) in lengths.enumerated() {
            running += length
            let next = index == lengths.count - 1 ? available(in: bounds) : running.rounded()
            panes.append(slab(from: position, length: next - edge, in: bounds))
            position += next - edge
            edge = next
            if index < lengths.count - 1 {
                dividers.append(slab(from: position, length: thickness(in: bounds), in: bounds))
                position += thickness(in: bounds)
            }
        }
        return Frames(panes: panes, dividers: dividers)
    }

    /// The shares after divider `index` is dragged `delta` points along the axis. Only the
    /// two panes either side of it change, and neither goes below the minimum; a pair
    /// already too short for two minimums does not move at all.
    public func fractions(draggingDivider index: Int, by delta: Double, in bounds: CGRect) -> [Double] {
        var lengths = paneLengths(in: bounds)
        guard lengths.indices.contains(index + 1), index >= 0 else { return fractions }
        let pair = lengths[index] + lengths[index + 1]
        guard pair >= 2 * minimumPaneLength else { return fractions }
        let leading = min(max(lengths[index] + delta, minimumPaneLength), pair - minimumPaneLength)
        lengths[index] = leading
        lengths[index + 1] = pair - leading
        let total = lengths.reduce(0, +)
        guard total > 0 else { return fractions }
        return lengths.map { $0 / total }
    }

    // MARK: - Lengths

    /// Each pane's length along the axis before rounding, minimums applied where they fit.
    ///
    /// A pane under the minimum is raised to it, and what it took is shared out among the
    /// others in proportion to their shares; repeated, because that can push another pane
    /// under. At most one pass per pane, since each pass fixes at least one.
    func paneLengths(in bounds: CGRect) -> [Double] {
        let length = available(in: bounds)
        let shares = Split.evenOrScaled(fractions)
        var lengths = shares.map { $0 * length }
        guard length >= Double(shares.count) * minimumPaneLength else { return lengths }
        var pinned = Set<Int>()
        for _ in shares.indices {
            let short = lengths.indices.filter { !pinned.contains($0) && lengths[$0] < minimumPaneLength }
            guard !short.isEmpty else { break }
            pinned.formUnion(short)
            let free = lengths.indices.filter { !pinned.contains($0) }
            let left = length - Double(pinned.count) * minimumPaneLength
            let freeShare = free.map { shares[$0] }.reduce(0, +)
            for index in lengths.indices {
                lengths[index] = pinned.contains(index) ? minimumPaneLength : left * shares[index] / freeShare
            }
        }
        return lengths
    }

    private func thickness(in bounds: CGRect) -> Double {
        min(dividerThickness, extent(of: bounds) / Double(max(fractions.count - 1, 1)))
    }

    private func available(in bounds: CGRect) -> Double {
        max(extent(of: bounds) - Double(max(fractions.count - 1, 0)) * thickness(in: bounds), 0)
    }

    private func extent(of bounds: CGRect) -> Double {
        axis == .horizontal ? bounds.width : bounds.height
    }

    private func start(of bounds: CGRect) -> Double {
        axis == .horizontal ? bounds.minX : bounds.minY
    }

    private func slab(from position: Double, length: Double, in bounds: CGRect) -> CGRect {
        axis == .horizontal
            ? CGRect(x: position, y: bounds.minY, width: length, height: bounds.height)
            : CGRect(x: bounds.minX, y: position, width: bounds.width, height: length)
    }
}

extension Split {

    /// `fractions` scaled to sum to 1, or even when they cannot be widths — `normalised()`'s
    /// rule, for shares that arrive without a split around them.
    static func evenOrScaled(_ fractions: [Double]) -> [Double] {
        let usable = fractions.filter { $0.isFinite && $0 > 0 }
        guard !fractions.isEmpty else { return [] }
        guard usable.count == fractions.count else {
            return Array(repeating: 1 / Double(fractions.count), count: fractions.count)
        }
        let total = usable.reduce(0, +)
        return usable.map { $0 / total }
    }
}
