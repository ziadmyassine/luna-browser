//
//  LunaWebView.swift
//  Luna
//
//  Every page's web view, for what `WKWebView` leaves to AppKit: the page's
//  right-click menu, and ⌘Z and ⌘S in a Markdown editor. BrowserKit builds
//  the views through `WebViewFactory.makeView`, which launch points here.
//

import AppKit
import BrowserKit
import WebKit

@MainActor
final class LunaWebView: WKWebView {

    /// Set for the length of `takeFocus`, Luna's own hand-over of the keyboard.
    var isTakingFocusDeliberately = false

    /// WebKit's own item. There is no public way to learn which link was
    /// right-clicked, so Open Link in New Tab sends this one and marks the tab
    /// it makes as a background one (`TabController.nextNewTabIsBackground`).
    static let newWindowItem = "WKMenuItemIdentifierOpenLinkInNewWindow"

    /// WebKit's own download items, which download nothing in an app's web
    /// view (`TabController+ContextMenu.swift`).
    static let downloadItems: [String: ContextMenuDownload] = [
        "WKMenuItemIdentifierDownloadImage": .image,
        "WKMenuItemIdentifierDownloadLinkedFile": .link,
        "WKMenuItemIdentifierDownloadMedia": .media
    ]

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        offerLinkInNewTab(in: menu)
        takeOverDownloads(in: menu)
        offerSendLink(in: menu)
    }

    private func offerLinkInNewTab(in menu: NSMenu) {
        guard let newWindow = menu.items.first(where: { $0.identifier?.rawValue == Self.newWindowItem }),
              newWindow.action != nil else { return }
        let item = NSMenuItem(
            title: String(localized: "Open Link in New Tab"), action: #selector(openLinkInNewTab(_:)), keyEquivalent: ""
        )
        item.target = self
        item.representedObject = newWindow
        menu.insertItem(item, at: menu.index(of: newWindow))
    }

    @objc private func openLinkInNewTab(_ sender: NSMenuItem) {
        guard let newWindow = sender.representedObject as? NSMenuItem, let action = newWindow.action else { return }
        tab?.nextNewTabIsBackground = true
        NSApp.sendAction(action, to: newWindow.target, from: newWindow)
    }

    /// Kept under WebKit's title and identifier, so the menu reads as it did.
    /// Every time rather than only once the page has said what is under the
    /// pointer: its report is still on its way while the menu opens.
    private func takeOverDownloads(in menu: NSMenu) {
        for item in menu.items {
            guard let id = item.identifier?.rawValue, Self.downloadItems[id] != nil, item.action != nil,
                  let original = item.copy() as? NSMenuItem else { continue }
            // A copy, tag and represented object and all: WebKit reads its
            // item's own from the sender.
            item.representedObject = original
            item.target = self
            item.action = #selector(downloadFromMenu(_:))
        }
    }

    @objc private func downloadFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.identifier?.rawValue, let kind = Self.downloadItems[id] else { return }
        if tab?.downloadFromContextMenu(kind) == true { return }
        // The page never said, as a page whose scripts cannot run: WebKit's
        // own item, which is all there was before.
        guard let original = sender.representedObject as? NSMenuItem, let action = original.action else { return }
        NSApp.sendAction(action, to: original.target, from: original)
    }

    /// Below Download Linked File, while Settings › Downloads has a download
    /// manager turned on. Offered before the page has said which link it is;
    /// `SendLink` refuses a link another app cannot fetch. Not in a private
    /// window: the other app keeps the link and its cookies in its history.
    func offerSendLink(in menu: NSMenu) {
        guard Aria2RPC.isEnabled, configuration.websiteDataStore.isPersistent,
              let download = menu.items.first(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierDownloadLinkedFile" })
        else { return }
        let item = NSMenuItem(title: SendLink.menuTitle, action: #selector(sendLink(_:)), keyEquivalent: "")
        item.target = self
        menu.insertItem(item, at: menu.index(of: download) + 1)
    }

    @objc private func sendLink(_ sender: NSMenuItem) {
        SendLink.send(tab?.contextMenuHit?.link, from: self, in: window)
    }

    private var tab: TabController? { uiDelegate as? TabController }

    // MARK: - Mouse Back and Forward (#252)

    /// A mouse's thumb buttons: 3 is Back and 4 is Forward. WebKit hands them
    /// to the page and nothing else answers them. On the way up, as Chrome and
    /// Firefox do.
    override func otherMouseUp(with event: NSEvent) {
        super.otherMouseUp(with: event)
        switch event.buttonNumber {
        case 3 where canGoBack: goBack()
        case 4 where canGoForward: goForward()
        default: break
        }
    }

    // MARK: - Unpainted edge (#218)

    // Widened in one step (`ContentCardView.beginGeometryTransition`), the view's
    // own layer grows at once and the web process's layers catch up a few frames
    // later. The strip between them is this layer, which WebKit fills from the
    // view's appearance: `#1e1e1e` under dark chrome on a white page, a black
    // band down the trailing edge while the sidebar hid. The page's colour fills
    // it instead. `underPageBackgroundColor` alone does not reach it — that
    // paints a web-process layer, which is as stale as the rest.
    //
    // Set where the colour changes, not on the next display pass: the page can
    // report its colour and be widened before that pass runs. `updateLayer`
    // sets it again because WebKit's own `updateLayer` writes the appearance
    // fill back. And set on every resize, which is when the strip shows: the
    // colour can change without the KVO firing — on a light system under a
    // dark window, a white page read white and no change was ever observed.

    private var pageColourObservation: NSKeyValueObservation?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        pageColourObservation = observe(\.underPageBackgroundColor) { view, _ in
            MainActor.assumeIsolated { view.fillWithPageColour() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Luna builds its views in code")
    }

    override func updateLayer() {
        super.updateLayer()
        fillWithPageColour()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fillWithPageColour()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        fillWithPageColour()
    }

    private func fillWithPageColour() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = underPageBackgroundColor.cgColor
        }
    }

    // MARK: - Markdown Edit

    // While Edit shows, WebKit files the typing on the document's own undo
    // list and ⌘Z is answered here, ahead of the window. The window's list
    // (`windowWillReturnUndoManager`) also holds closed tabs, and once it runs
    // dry it restores hidden elements; neither may answer ⌘Z in the editor.
    // Outside Edit the web view does not respond to `undo:` at all, so the
    // window answers exactly as it did.

    override var undoManager: UndoManager? {
        tab?.editorUndoManager ?? super.undoManager
    }

    override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(undo(_:)) || selector == #selector(redo(_:)) {
            return tab?.editorUndoManager != nil
        }
        return super.responds(to: selector)
    }

    @objc func undo(_ sender: Any?) {
        tab?.editorUndoManager?.undo()
    }

    @objc func redo(_ sender: Any?) {
        tab?.editorUndoManager?.redo()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let list = tab?.editorUndoManager {
            if item.action == #selector(undo(_:)) { return list.canUndo }
            if item.action == #selector(redo(_:)) { return list.canRedo }
        }
        return super.validateUserInterfaceItem(item)
    }

    /// ⌘S saves in Edit whatever it is bound to elsewhere: the sidebar toggle
    /// defaults to it and can be rebound. A view's key equivalent is asked
    /// before the main menu's, so this wins in Edit and passes everywhere else.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let tab, tab.readingView == .edit, !isHiddenOrHasHiddenAncestor,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "s" {
            if tab.saveEdits(explicit: true) { PageToast.saved.show(in: window) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
