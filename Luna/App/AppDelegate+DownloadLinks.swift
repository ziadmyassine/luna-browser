//
//  AppDelegate+DownloadLinks.swift
//  Luna
//
//  File ▸ Download Linked Files…, and the Command Bar row it makes: the page
//  in front's file links, picked by type on the Downloads button, then queued.
//

import AppKit

extension AppDelegate {

    @objc func downloadLinkedFiles(_ sender: Any?) {
        guard let session, session.canUsePageTools,
              let webView = session.activeController?.webView,
              let window = browserWindow?.window,
              let site = downloadsSite()
        else { return }
        if LinkPicker.controller.isPresented { return LinkPicker.controller.dismiss() }
        let page = session.activeURL
        let spaceID = session.activeSpaceID
        Task { @MainActor [weak session] in
            let groups = LinkHarvest.groups(from: await LinkHarvest.harvest(in: webView), page: page)
            guard !groups.isEmpty else { return PageToast.noLinkedFiles.show(in: window) }
            LinkPicker.present(groups, in: window, from: site.anchor, edge: site.edge) { [weak self, weak session] urls in
                guard let self, let downloads else { return }
                downloads.enqueue(urls, from: page, inSpace: spaceID, session: session)
                downloadsPanel?.announce(in: window, from: site.anchor, edge: site.edge)
            }
        }
    }
}
