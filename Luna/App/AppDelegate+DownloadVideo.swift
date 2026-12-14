//
//  AppDelegate+DownloadVideo.swift
//  Luna
//
//  File ▸ Download Video…, and the Command Bar row it makes: the HLS video
//  the page in front is playing, its quality picked on the Downloads button,
//  then fetched and joined into an .mp4. A page with none, or with one Luna
//  will not fetch, gets a toast that says so.
//

import AppKit

extension AppDelegate {

    @objc func downloadVideo(_ sender: Any?) {
        guard let session, session.canUsePageTools,
              let webView = session.activeController?.webView,
              let window = browserWindow?.window,
              let site = downloadsSite()
        else { return }
        if VideoPicker.controller.isPresented { return VideoPicker.controller.dismiss() }
        let page = session.activeURL
        let spaceID = session.activeSpaceID
        let title = webView.title ?? ""
        let userAgent = DownloadManager.userAgent(of: webView)
        let fetcher = HLSFetcher(store: webView.configuration.websiteDataStore, userAgent: userAgent, page: page)
        Task { @MainActor [weak session] in
            let found = await VideoDetect.playlists(in: webView)
            guard !found.isEmpty else { return PageToast.noVideo.show(in: window) }
            let offers: [VideoOffer]
            do throws(HLS.Refusal) {
                offers = try await VideoSurvey.offers(from: found, fetcher: fetcher)
            } catch {
                return PageToast.videoRefused(error).show(in: window)
            }
            guard !offers.isEmpty else { return PageToast.noVideo.show(in: window) }
            VideoPicker.present(offers, in: window, from: site.anchor, edge: site.edge) { [weak self, weak session] quality in
                let grab = VideoGrab(quality: quality, userAgent: userAgent, page: page)
                self?.downloads?.start(grab, named: title, inSpace: spaceID, session: session)
            }
        }
    }
}
