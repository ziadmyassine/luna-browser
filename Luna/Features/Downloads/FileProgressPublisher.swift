//
//  FileProgressPublisher.swift
//  Luna
//
//  A download's progress, published for other processes: Finder draws it as
//  the bar on the `.lunadownload` file, the Dock as the bar on the Downloads
//  stack, and both offer a cancel. They find it through
//  `Progress.addSubscriber(forFileURL:)`, which is why `fileURL` is set.
//
//  Publishing a copy rather than WebKit's own `Progress` follows DuckDuckGo's
//  `FileProgressPresenter` (Apache-2.0): WebKit's object is not ours to
//  re-kind, and a `Progress` can be published only once, while a resumed
//  download needs publishing again.
//

import AppKit
import Foundation

@MainActor
final class FileProgressPublisher {

    private let published: Progress
    private var observations: [NSKeyValueObservation] = []
    private var isPublished = true

    /// - Parameters:
    ///   - fileURL: the partial file, which is what is on disk while the bytes
    ///     arrive and so what Finder can draw a bar on.
    ///   - onCancel: Finder's or the Dock's cancel, delivered on the main actor.
    ///
    /// No fly-to image: Luna throws the file at its own Downloads button at the
    /// same moment (`DownloadFlight`), and a second icon flying to the Dock at
    /// once reads as two downloads.
    init(mirroring source: Progress, fileURL: URL, icon: NSImage?, onCancel: @escaping @MainActor () -> Void) {
        let progress = Progress(totalUnitCount: source.totalUnitCount)
        progress.completedUnitCount = source.completedUnitCount
        progress.kind = .file
        progress.fileOperationKind = .downloading
        progress.fileURL = fileURL
        if let icon { progress.setUserInfoObject(icon, forKey: .fileIconKey) }
        progress.isPausable = false
        // Called on whatever thread the cancel arrived on.
        progress.cancellationHandler = {
            Task { @MainActor in onCancel() }
        }
        published = progress

        // Both counts are plain integers, so copying them from any thread is safe.
        observations = [
            source.observe(\.completedUnitCount) { source, _ in
                progress.completedUnitCount = source.completedUnitCount
            },
            source.observe(\.totalUnitCount) { source, _ in
                progress.totalUnitCount = source.totalUnitCount
            }
        ]
        progress.publish()
    }

    /// Takes the bar off the file and the Dock. Called once the download has
    /// finished, failed or been paused.
    func unpublish() {
        guard isPublished else { return }
        isPublished = false
        observations.forEach { $0.invalidate() }
        observations = []
        published.unpublish()
    }
}
