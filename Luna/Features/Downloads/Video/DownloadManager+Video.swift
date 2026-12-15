//
//  DownloadManager+Video.swift
//  Luna
//
//  Where a video grab becomes a Downloads row: one slot of the queue like any
//  download, the same progress on the row, in Finder and in the Dock, the
//  same quarantine record once the .mp4 is in place. A grab is never written
//  down for the next launch: there are no resume data and no partial file to
//  continue, so Retry starts it again from the first segment.
//

import Foundation

extension DownloadManager {

    /// A row for `grab`, saved as `<named>.mp4`. Starts at once when a slot
    /// is free, otherwise waits its turn.
    @discardableResult
    func start(_ grab: VideoGrab, named title: String, inSpace spaceID: UUID?, session: BrowserSession?) -> DownloadItem {
        let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = DownloadDestination.sanitize((base.isEmpty ? String(localized: "Video") : base) + ".mp4")
        let request = URLRequest(url: grab.quality.video)
        let item = DownloadItem(request: request, pageURL: grab.page, filename: name, spaceID: spaceID, session: session)
        videos[item.id] = grab
        let hasRoom = queue.hasRoom(running: running)
        if !hasRoom {
            item.queue(resumeData: nil)
            queue.park(item.id)
        }
        add(item)
        if hasRoom { startVideo(item) }
        return item
    }

    /// From `start` for a row that is a grab: fetched again from the top.
    func startVideo(_ item: DownloadItem) {
        guard let grab = videos[item.id] else { return }
        guard let store = spaceStore(of: item) else {
            // Its window has gone. Left queued it would wait for good.
            item.pause(resumeData: nil)
            onChange?()
            return
        }
        item.restart()
        onChange?()
        Task { @MainActor in
            let destination = claim(await DownloadDestination.resolve(item.filename), for: item)
            // Paused or removed while the folder was read.
            guard videos[item.id] === grab, item.state == .inProgress, !grab.isRunning else { return }
            let placeholder = DownloadDestination.partial(for: destination)
            FileManager.default.createFile(atPath: placeholder.path(percentEncoded: false), contents: nil)
            grab.placeholder = placeholder
            grab.start(store: store) { [weak self, weak item] outcome in
                guard let self, let item else { return }
                ended(item, grab: grab, outcome)
            }
            item.willWrite(to: destination, progress: grab.progress)
            let progress = grab.progress
            grab.publisher = FileProgressPublisher(mirroring: progress, fileURL: placeholder, icon: item.icon) { [weak self, weak item] in
                guard let self, let item else { return }
                stopVideo(item, cancelling: true)
            }
            grab.observation = grab.progress.observe(\.fractionCompleted) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.progressChanged() }
            }
            started(item)
        }
    }

    /// A pause for a row WebKit is not carrying: one in slices, or a grab.
    func pauseOutsideWebKit(_ item: DownloadItem) -> Bool {
        if segments[item.id] != nil {
            pauseSegments(of: item)
            return true
        }
        guard videos[item.id]?.isRunning == true else { return false }
        stopVideo(item)
        return true
    }

    /// Pause, or Finder's and the Dock's cancel. Either way the next start
    /// is from the first segment.
    func stopVideo(_ item: DownloadItem, cancelling: Bool = false) {
        guard let grab = videos[item.id], grab.isRunning else { return }
        grab.stopsAsCancel = cancelling
        grab.stop()
    }

    private func ended(_ item: DownloadItem, grab: VideoGrab, _ outcome: VideoGrab.Outcome) {
        grab.end()
        let cancelled = grab.stopsAsCancel
        grab.stopsAsCancel = false
        switch outcome {
        case let .finished(output):
            if let destination = item.destination {
                let manager = FileManager.default
                let target = DownloadDestination.unique(destination) { manager.fileExists(atPath: $0.path(percentEncoded: false)) }
                if (try? manager.moveItem(at: output, to: target)) == nil {
                    grab.removeWork()
                    item.fail(.file, resumeData: nil)
                    onChange?()
                    return promote()
                }
                if target != destination { item.willWrite(to: target, progress: item.progress) }
            }
            grab.removeWork()
            complete(item)
        case let .failed(reason):
            item.fail(reason, resumeData: nil)
            onChange?()
            promote()
        case .stopped:
            if cancelled { item.fail(.user, resumeData: nil) } else { item.pause(resumeData: nil) }
            onChange?()
            promote()
        }
    }
}
