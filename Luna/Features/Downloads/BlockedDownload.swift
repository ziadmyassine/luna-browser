//
//  BlockedDownload.swift
//  Luna
//
//  A download §15.4 stopped, held open while the toast asks about it.
//

import Foundation
import WebKit

/// Nothing reaches the disk before `allow`: WebKit waits for the destination.
///
/// The download itself is kept because its address cannot be asked for again. A
/// `blob:` link belongs to the frame that made it, and requested from the page it
/// fails; a one-time link is spent.
@MainActor
final class BlockedDownload: NSObject, WKDownloadDelegate {

    private let download: WKDownload
    private var allowed: Bool?
    private var waiting: CheckedContinuation<Bool, Never>?
    /// It failed before the answer, which its new owner has yet to hear.
    private var failure: (error: any Error, resumeData: Data?)?

    init(_ download: WKDownload) {
        self.download = download
        super.init()
        download.delegate = self
    }

    /// - Parameter start: gives the download its owner, who sets its delegate.
    func allow(_ start: (WKDownload) -> Void) {
        guard allowed == nil else { return }
        start(download)
        if let failure {
            download.delegate?.download?(download, didFailWithError: failure.error, resumeData: failure.resumeData)
        }
        answer(true)
    }

    func refuse() {
        guard allowed == nil else { return }
        if waiting == nil { download.cancel() }
        answer(false)
    }

    private func answer(_ answer: Bool) {
        allowed = answer
        waiting?.resume(returning: answer)
        waiting = nil
    }

    // MARK: WKDownloadDelegate

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let goesAhead = if let allowed { allowed } else { await withCheckedContinuation { waiting = $0 } }
        guard goesAhead, let owner = download.delegate, owner !== self else { return nil }
        return await owner.download(download, decideDestinationUsing: response, suggestedFilename: suggestedFilename)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        failure = (error, resumeData)
    }

    /// As `DownloadTask`: WebKit's default refuses every challenge.
    func download(
        _ download: WKDownload,
        respondTo challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        (.performDefaultHandling, nil)
    }
}
