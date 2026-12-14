//
//  DownloadTask.swift
//  Luna
//
//  The `WKDownloadDelegate` for one download. Its own file because
//  `DownloadManager` is long enough without it; the three traps it works
//  around are written up at the top of `DownloadManager.swift`.
//

import AppKit
import Foundation
import WebKit

/// One per download, retained by `DownloadManager.tasks`. See trap 1.
@MainActor
final class DownloadTask: NSObject, WKDownloadDelegate {

    private unowned let manager: DownloadManager
    let item: DownloadItem
    let download: WKDownload
    /// See `DownloadManager.adopt`.
    private let webView: WKWebView?
    private var progressObservation: NSKeyValueObservation?
    /// The bar Finder and the Dock draw while the bytes arrive.
    private var filePublisher: FileProgressPublisher?
    /// Over the cap: parked once the first bytes are on disk, so its resume
    /// data has a partial file to point at (`DownloadManager.resumableData`).
    private var waitsForFirstBytes = false

    init(manager: DownloadManager, item: DownloadItem, download: WKDownload, webView: WKWebView?) {
        self.manager = manager
        self.item = item
        self.download = download
        self.webView = webView
        super.init()
    }

    /// Picked up from resume data, which goes on writing where it wrote before.
    func resumed() {
        item.resumed(progress: download.progress)
        observeProgress(download.progress)
    }

    /// Finder's or the Dock's cancel. WebKit answers `cancel` through its
    /// completion handler and does not call `didFailWithError` (measured on
    /// macOS 26.5), so the row is told here. The resume data is kept for Retry.
    func cancel() {
        stopObserving()
        download.cancel { [weak self] resumeData in
            guard let self else { return }
            manager.cancelled(self, resumeData: resumeData)
        }
    }

    /// Cancels keeping the resume data, for a quit.
    func pause(_ done: @escaping @MainActor (Data?) -> Void) {
        stopObserving()
        download.cancel { resumeData in done(resumeData) }
    }

    // MARK: Destination

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let name = DownloadDestination.sanitize(
            item.requestedName ?? (suggestedFilename.isEmpty ? item.filename : suggestedFilename)
        )

        // An expired link answers 403 with a page of HTML, which is not the
        // file and is not saved as one.
        if let status = (response as? HTTPURLResponse)?.statusCode,
           let refused = DownloadInterruptReason(status: status) {
            item.fail(refused, resumeData: nil)
            return nil
        }

        // §15.4 — ask before writing anything that runs when it is opened.
        // Awaited here on purpose: WebKit holds the download until we answer,
        // so a declined warning cancels it before a byte hits the disk.
        let risky = DownloadRisk.isRisky(filename: name)
        if let approved = await manager.agentApproval?(download.webView, name, risky) {
            guard approved else { return nil }
        } else if risky, await !confirmRisky(name) {
            return nil
        }

        let window = download.webView?.window
        guard let decided = await DownloadDestination.decide(name, ask: { name, folder in
            await Self.askWhereToSave(name, in: folder, window: window)
        }) else { return nil }
        let destination = manager.claim(decided, for: item)
        let partial = DownloadDestination.partial(for: destination)
        // No download owns it once `claim` has passed it over: leftovers of
        // one the user removed, or of a file the save panel replaced.
        try? FileManager.default.removeItem(at: partial)
        // Nil cancels WebKit's request; the slices fetch the file instead.
        if manager.segment(self, response: response, destination: destination, partial: partial) { return nil }
        item.willWrite(to: destination, partial: partial, progress: download.progress, response: response)
        observeProgress(download.progress)
        manager.started(item)
        waitsForFirstBytes = manager.mustWait(item)
        return partial
    }

    private func confirmRisky(_ name: String) async -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Download “\(name)”?")
        alert.informativeText = String(
            localized: "This file can run programs on your Mac. Only open it if you trust where it came from."
        )
        alert.addButton(withTitle: String(localized: "Download"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        // Escape must map to Cancel, and the destructive answer must not be the
        // one a stray Return press picks.
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
        }
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A sheet on the window the download came from, so it reads as that
    /// page's question; app-modal only when there is no such window.
    private static func askWhereToSave(_ name: String, in folder: URL, window: NSWindow?) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.directoryURL = folder
        panel.canCreateDirectories = true
        let response = if let window {
            await panel.beginSheetModal(for: window)
        } else {
            panel.runModal()
        }
        return response == .OK ? panel.url : nil
    }

    // MARK: Progress (trap 3)

    private func observeProgress(_ progress: Progress) {
        publish(progress)
        // WebKit updates `Progress` on the main thread; `assumeIsolated` states
        // that rather than hiding it behind an unchecked conformance — same
        // pattern as `TabController.attach`.
        progressObservation = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.progressed() }
        }
    }

    private func progressed() {
        guard waitsForFirstBytes, download.progress.completedUnitCount > 0 else { return manager.progressChanged() }
        waitsForFirstBytes = false
        manager.park(self)
    }

    private func publish(_ progress: Progress) {
        filePublisher?.unpublish()
        filePublisher = item.partialURL.map { partial in
            FileProgressPublisher(mirroring: progress, fileURL: partial, icon: item.icon) { [weak self] in
                self?.cancel()
            }
        }
    }

    private func stopObserving() {
        progressObservation?.invalidate()
        progressObservation = nil
        filePublisher?.unpublish()
        filePublisher = nil
    }

    // MARK: Completion

    func downloadDidFinish(_ download: WKDownload) {
        stopObserving()
        manager.finished(item, download: download)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        stopObserving()
        manager.failed(item, download: download, error: error, resumeData: resumeData)
    }

    // MARK: Redirects and auth

    func download(
        _ download: WKDownload,
        decidedPolicyForHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> WKDownload.RedirectPolicy {
        .allow
    }

    /// Without this the default is `rejectProtectionSpace`, which breaks every
    /// download behind basic auth or a client certificate.
    func download(
        _ download: WKDownload,
        respondTo challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        (.performDefaultHandling, nil)
    }
}
