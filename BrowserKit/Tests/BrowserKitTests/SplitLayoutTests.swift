@testable import BrowserKit
import CoreGraphics
import Testing

/// Where a split's panes and dividers go, and how a divider drag turns back into shares.
@Suite("Split layout (§10.1)")
struct SplitLayoutTests {

    private let bounds = CGRect(x: 0, y: 0, width: 1001, height: 600)

    private func layout(
        _ fractions: [Double],
        axis: Split.Axis = .horizontal,
        minimum: Double = 200
    ) -> SplitLayout {
        SplitLayout(axis: axis, fractions: fractions, dividerThickness: 1, minimumPaneLength: minimum)
    }

    @Test func twoEvenPanesShareTheWidthAroundTheDivider() {
        let frames = layout([0.5, 0.5]).frames(in: bounds)
        #expect(frames.panes == [
            CGRect(x: 0, y: 0, width: 500, height: 600),
            CGRect(x: 501, y: 0, width: 500, height: 600)
        ])
        #expect(frames.dividers == [CGRect(x: 500, y: 0, width: 1, height: 600)])
    }

    /// Panes, dividers and nothing else: no gap and no overlap, whatever the shares round to.
    @Test(arguments: [2, 3, 4])
    func panesAndDividersTileTheBoundsExactly(count: Int) {
        let fractions = (0..<count).map { Double($0 + 1) }
        let total = fractions.reduce(0, +)
        let frames = layout(fractions.map { $0 / total }, minimum: 50).frames(in: bounds)
        #expect(frames.panes.count == count)
        #expect(frames.dividers.count == count - 1)
        let pieces = zip(frames.panes, frames.dividers).flatMap { [$0.0, $0.1] } + [frames.panes.last!]
        var x = bounds.minX
        for piece in pieces {
            #expect(piece.minX == x)
            #expect(piece.width == piece.width.rounded(), "a pane landed between pixels")
            x = piece.maxX
        }
        #expect(x == bounds.maxX)
    }

    /// `.vertical` stacks in increasing y, which is top to bottom in the flipped view it draws in.
    @Test func verticalStacksAlongY() {
        let frames = layout([0.5, 0.5], axis: .vertical).frames(in: CGRect(x: 10, y: 0, width: 800, height: 601))
        #expect(frames.panes == [
            CGRect(x: 10, y: 0, width: 800, height: 300),
            CGRect(x: 10, y: 301, width: 800, height: 300)
        ])
        #expect(frames.dividers == [CGRect(x: 10, y: 300, width: 800, height: 1)])
    }

    /// A window narrowed under a thin pane keeps that pane at its minimum and takes the
    /// width from the other.
    @Test func aPaneNeverDrawsNarrowerThanTheMinimumWhileThereIsRoom() {
        let frames = layout([0.1, 0.9]).frames(in: bounds)
        #expect(frames.panes[0].width == 200)
        #expect(frames.panes[1].width == 800)
    }

    /// Too narrow for every minimum, the shares are drawn as they are rather than overflowing.
    @Test func tooNarrowForTheMinimumsFallsBackToTheShares() {
        let frames = layout([0.25, 0.75]).frames(in: CGRect(x: 0, y: 0, width: 301, height: 100))
        #expect(frames.panes[0].width == 75)
        #expect(frames.panes[1].width == 225)
    }

    @Test func draggingADividerMovesOnlyItsTwoPanes() {
        let dragged = layout([0.25, 0.25, 0.5], minimum: 50).fractions(draggingDivider: 0, by: 99, in: bounds)
        let frames = layout(dragged, minimum: 50).frames(in: bounds)
        #expect(frames.panes[0].width == 349)
        #expect(frames.panes[1].width == 151)
        #expect(frames.panes[2].width == 499)
        #expect(abs(dragged.reduce(0, +) - 1) < 1e-9)
    }

    @Test func aDragStopsAtTheMinimum() {
        let left = layout([0.5, 0.5]).fractions(draggingDivider: 0, by: -10_000, in: bounds)
        #expect(layout(left).frames(in: bounds).panes[0].width == 200)
        let right = layout([0.5, 0.5]).fractions(draggingDivider: 0, by: 10_000, in: bounds)
        #expect(layout(right).frames(in: bounds).panes[1].width == 200)
    }

    @Test func aDividerThatDoesNotExistChangesNothing() {
        #expect(layout([0.5, 0.5]).fractions(draggingDivider: 1, by: 50, in: bounds) == [0.5, 0.5])
    }

    @Test func emptyBoundsGiveEmptyFrames() {
        let frames = layout([0.5, 0.5]).frames(in: .zero)
        #expect(frames.panes.allSatisfy { $0.width == 0 })
    }
}
