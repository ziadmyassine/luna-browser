//
//  SplitDropHover.swift
//  Luna
//
//  §10.2's placeholder while a torn-off tab is over the page: the half its pane
//  would take, shown once the pointer has rested in one zone for
//  `SplitDropZone.hoverDelay`. A zone change hides it and starts the wait again,
//  so a tab passing over the page on its way to becoming a window draws nothing.
//
//  The mark is §6.6's drop box (`SidebarGroupDropView`): a dashed line is what
//  Luna draws where a thing goes.
//

import AppKit

@MainActor
final class SplitDropHover {

    private let mark = SidebarGroupDropView()
    private weak var host: NSView?
    private var waiting: (edge: SplitDropZone.Edge, work: DispatchWorkItem)?
    private(set) var shown: SplitDropZone.Edge?

    init(host: NSView) {
        self.host = host
    }

    /// The zone under the pointer, or nil for the middle, off the page, or the
    /// drag over.
    func update(_ edge: SplitDropZone.Edge?) {
        guard edge != (waiting?.edge ?? shown) else { return }
        waiting?.work.cancel()
        waiting = nil
        if shown != nil {
            shown = nil
            mark.show(nil)
        }
        guard let edge else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.reveal(edge) }
        }
        waiting = (edge, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + SplitDropZone.hoverDelay, execute: work)
    }

    private func reveal(_ edge: SplitDropZone.Edge) {
        waiting = nil
        guard let host else { return }
        if mark.superview !== host { host.addSubview(mark) }
        shown = edge
        let box = SplitDropZone.paneBox(for: edge, in: host.bounds, isFlipped: host.isFlipped)
        mark.show(box.insetBy(dx: Tokens.Metric.rowInset, dy: Tokens.Metric.rowInset))
    }
}
