//
//  PaneBarsController.swift
//  Luna
//
//  A `PaneBar` over each pane of the split a window is showing, each fed from
//  its own pane's tab and acting on that tab — not on `activeTabID`, which is
//  only ever one of them. `PageChromeController` is the same job for the one
//  page bar; this follows its pattern, per pane: a tab-state observer carries
//  each pane's progress, and the window's `render()` carries which panes there
//  are and which has focus.
//

import AppKit
import BrowserKit

extension PaneBarModel {

    /// A pane's bar, from its tab's live state, or from the stored tab while the
    /// page has none (a tab not yet woken).
    init(state: TabState?, tab: Tab?, isFocused: Bool) {
        let title = state?.title ?? ""
        self.init(
            url: state?.url ?? tab?.url,
            title: title.isEmpty ? tab?.title ?? "" : title,
            canGoBack: state?.canGoBack ?? false,
            canGoForward: state?.canGoForward ?? false,
            isLoading: state?.isLoading ?? false,
            progress: state?.progress ?? 0,
            isFocused: isFocused
        )
    }
}

@MainActor
final class PaneBarsController: WindowScoped {

    let session: BrowserSession
    let windowID: UUID
    /// Internal for the tests.
    private(set) var bars: [UUID: PaneBar] = [:]
    private var focused: UUID?
    private var observation: ObservationToken?

    init(session: BrowserSession, windowID: UUID) {
        self.session = session
        self.windowID = windowID
        observation = session.addTabStateObserver { [weak self] id, state in self?.apply(id, state) }
    }

    /// Puts a bar in each of `split`'s panes in `content`, or — with nil — takes
    /// them all away. Called on every render, so a bar already standing in its
    /// pane is left there: moving it would drop the pointer's hover and press.
    func show(_ split: Split?, in content: SplitContentView?, focused: UUID?) {
        guard let split, let content else {
            for bar in bars.values { bar.removeFromSuperview() }
            bars = [:]
            self.focused = nil
            return
        }
        self.focused = focused
        for (id, bar) in bars where !split.contains(id) {
            bar.removeFromSuperview()
            bars[id] = nil
        }
        for id in split.tabIDs {
            let bar = bars[id] ?? makeBar(for: id)
            if let slot = content.barSlot(forPane: id), bar.superview !== slot {
                content.setBar(bar, forPane: id)
            }
            bar.update(model(for: id))
        }
    }

    /// `⌘L` in a split: the focused pane's address, handed to §9.1 as a click
    /// on it would. False when no pane bar is on screen.
    func beginEditing() -> Bool {
        guard let focused, let bar = bars[focused], bar.window != nil, !bar.isHiddenOrHasHiddenAncestor else {
            return false
        }
        bar.pill.handOff()
        return true
    }

    private func model(for id: UUID) -> PaneBarModel {
        PaneBarModel(state: session.controller(for: id)?.state, tab: session.tab(id), isFocused: id == focused)
    }

    private func apply(_ id: UUID, _ state: TabState) {
        bars[id]?.update(PaneBarModel(state: state, tab: session.tab(id), isFocused: id == focused))
    }

    private func makeBar(for id: UUID) -> PaneBar {
        let bar = PaneBar()
        bars[id] = bar
        bar.onFocusRequest = { [weak self] in
            guard let self else { return }
            session.focusPane(tabID: id, inWindow: windowID)
        }
        bar.onBack = { [weak self] in self?.session.controller(for: id)?.goBack() }
        bar.onForward = { [weak self] in self?.session.controller(for: id)?.goForward() }
        bar.onReload = { [weak self] in self?.session.controller(for: id)?.reload() }
        bar.onStop = { [weak self] in self?.session.controller(for: id)?.stop() }
        bar.onSwap = { [weak self] in
            guard let self, let split = session.split(containing: id) else { return }
            session.swapPanes(of: split.id)
        }
        bar.onClose = { [weak self] in self?.session.closePane(tabID: id) }
        // The page bar's hand-off: §9.1 opens standing on this pill, and since
        // the press focused this pane first, it commits to this pane's tab.
        bar.onHandOff = { [weak self] anchor in self?.presentCommandBar?(.editCurrentURL, anchor) }
        return bar
    }
}
