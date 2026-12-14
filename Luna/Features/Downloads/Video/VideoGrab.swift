//
//  VideoGrab.swift
//  Luna
//
//  One HLS video fetched and joined into an .mp4. `AVAssetDownloadURLSession`
//  was tried and is not used: its requests leave from nsurlsessiond with no
//  cookie, and the .movpkg it writes fails passthrough export
//  (docs/plans/downloads-manager.md, step 5a's spike). So the segments are
//  fetched here with the Space's cookies (`HLSFetcher`), written one after
//  another into one file per track (fMP4 after its init section, or MPEG-TS
//  as it comes), and `AVAssetExportSession` copies the tracks into one .mp4
//  without re-encoding.
//
//  Work happens in a folder of its own under the temporary directory. In the
//  downloads folder there is only an empty `.lunadownload` under the final
//  name, which holds the name and gives Finder something to draw a bar on.
//

import AVFoundation
import Foundation
import Synchronization
import WebKit

@MainActor
final class VideoGrab {

    enum Outcome {
        case finished(URL)
        case failed(DownloadInterruptReason)
        /// Paused or cancelled; the caller decides which.
        case stopped
    }

    let quality: VideoQuality
    let userAgent: String
    let page: URL?
    /// Bytes: fetched so far, of an estimate that firms up with each segment.
    private(set) var progress = Progress(totalUnitCount: -1)
    /// Where the bytes land and what mirrors them, while it runs.
    var placeholder: URL?
    var publisher: FileProgressPublisher?
    var observation: NSKeyValueObservation?
    /// The stop under way is a cancel, not a pause.
    var stopsAsCancel = false
    private var task: Task<Void, Never>?
    private var work: URL?

    /// Segments in flight at once. ponytail: chosen, not measured; bench it
    /// against a real CDN before changing it.
    nonisolated static let window = 4

    init(quality: VideoQuality, userAgent: String, page: URL?) {
        self.quality = quality
        self.userAgent = userAgent
        self.page = page
    }

    var isRunning: Bool { task != nil }

    /// Fetches and joins from the first segment. `onEnd` runs once, on the
    /// main actor, unless `discard` got there first.
    func start(store: WKWebsiteDataStore, onEnd: @escaping (Outcome) -> Void) {
        progress = Progress(totalUnitCount: -1)
        let work = FileManager.default.temporaryDirectory.appending(path: "luna-video-\(UUID().uuidString)", directoryHint: .isDirectory)
        self.work = work
        let fetcher = HLSFetcher(store: store, userAgent: userAgent, page: page)
        let quality = quality
        let progress = progress
        task = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                await Self.run(quality, in: work, fetcher: fetcher) { done, total in
                    Task { @MainActor in
                        progress.totalUnitCount = total
                        progress.completedUnitCount = done
                    }
                }
            }
            // A detached task is not this one's child, so a stop is passed on.
            let outcome = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self, task != nil else { return }
            task = nil
            if case .finished = outcome {} else { removeWork() }
            onEnd(outcome)
        }
    }

    /// Stops the fetch; `onEnd` gets `.stopped`.
    func stop() {
        task?.cancel()
    }

    /// Stops it with no word back and takes its files away: a quit, or the
    /// row going.
    func discard() {
        task?.cancel()
        task = nil
        end()
        removeWork()
    }

    /// Takes the Finder bar and the placeholder away.
    func end() {
        observation?.invalidate()
        observation = nil
        publisher?.unpublish()
        publisher = nil
        if let placeholder { try? FileManager.default.removeItem(at: placeholder) }
        placeholder = nil
    }

    func removeWork() {
        if let work { try? FileManager.default.removeItem(at: work) }
        work = nil
    }

    // MARK: - Off the main actor

    private struct Track {
        let media: HLS.Media
        let file: URL
        /// Segments only, without their tracks of the other kind.
        let keeps: [AVMediaType]
    }

    nonisolated private static func run(
        _ quality: VideoQuality,
        in work: URL,
        fetcher: HLSFetcher,
        report: @escaping @Sendable (Int64, Int64) -> Void
    ) async -> Outcome {
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let video = try await media(at: quality.video, with: fetcher)
            let audio = try await quality.audio.asyncMap { try await media(at: $0, with: fetcher) }
            let videoFile = work.appending(path: "video.\(fileExtension(of: video))")
            var tracks = [Track(media: video, file: videoFile, keeps: audio == nil ? [.video, .audio] : [.video])]
            if let audio {
                tracks.append(Track(media: audio, file: work.appending(path: "audio.\(fileExtension(of: audio))"), keeps: [.audio]))
            }

            let parts = tracks.map { [$0.media.map].compactMap(\.self) + $0.media.segments }
            let estimate = Int64(Double(quality.bandwidth) / 8 * video.duration)
            let counter = ByteCounter(parts: parts.reduce(0) { $0 + $1.count }, estimate: estimate, report: report)
            for (track, parts) in zip(tracks, parts) {
                try await fetch(parts, into: track.file, with: fetcher, counter: counter)
            }
            let output = work.appending(path: "joined.mp4")
            try await join(tracks, into: output)
            return .finished(output)
        } catch is CancellationError {
            return .stopped
        } catch let error as URLError where error.code == .cancelled {
            return .stopped
        } catch let failure as HLSFetcher.Failure {
            if case let .status(code) = failure { return .failed(.server(code)) }
            return .failed(.server(nil))
        } catch is HLS.Refusal {
            return .failed(.server(nil))
        } catch is JoinFailure {
            return .failed(.file)
        } catch {
            return Task.isCancelled ? .stopped : .failed(DownloadInterruptReason(error: error))
        }
    }

    nonisolated private static func media(at url: URL, with fetcher: HLSFetcher) async throws -> HLS.Media {
        guard case let .media(media) = try HLS.parse(try await fetcher.text(from: url), base: url) else { throw HLS.Refusal.unreadable }
        return media
    }

    /// What AVFoundation reads the joined file as: an init section means
    /// fMP4; otherwise the segments' own type, MPEG-TS when they say none.
    nonisolated private static func fileExtension(of media: HLS.Media) -> String {
        if media.map != nil { return "mp4" }
        let ext = media.segments.first?.url.pathExtension.lowercased() ?? ""
        return ["aac", "mp3", "ac3", "ec3", "m4a", "mp4", "m4s"].contains(ext) ? (ext == "m4s" ? "mp4" : ext) : "ts"
    }

    /// `parts` fetched `window` at a time and written in order. Each holds
    /// its data until those before it are written, so at most `window`
    /// segments are in memory.
    nonisolated private static func fetch(
        _ parts: [HLS.Segment],
        into file: URL,
        with fetcher: HLSFetcher,
        counter: ByteCounter
    ) async throws {
        guard FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil) else { throw JoinFailure() }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            var next = 0
            var written = 0
            var ready: [Int: Data] = [:]
            while next < min(window, parts.count) {
                let index = next
                group.addTask { (index, try await fetcher.data(from: parts[index].url, range: parts[index].range)) }
                next += 1
            }
            while let (index, data) = try await group.next() {
                ready[index] = data
                while let data = ready.removeValue(forKey: written) {
                    try handle.write(contentsOf: data)
                    written += 1
                    counter.add(data.count)
                }
                if next < parts.count {
                    let index = next
                    group.addTask { (index, try await fetcher.data(from: parts[index].url, range: parts[index].range)) }
                    next += 1
                }
            }
        }
    }

    private struct JoinFailure: Error {}

    /// Each track file's tracks into one composition, each kept at its
    /// offset from the file's first sample so muxed audio stays in sync,
    /// then copied into an .mp4.
    nonisolated private static func join(_ tracks: [Track], into output: URL) async throws {
        let composition = AVMutableComposition()
        for track in tracks {
            let asset = AVURLAsset(url: track.file)
            var sources: [AVAssetTrack] = []
            for type in track.keeps { sources += try await asset.loadTracks(withMediaType: type) }
            var ranges: [CMTimeRange] = []
            for source in sources { ranges.append(try await source.load(.timeRange)) }
            let origin = ranges.map(\.start).min() ?? .zero
            for (source, range) in zip(sources, ranges) {
                let into = composition.addMutableTrack(withMediaType: source.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid)
                guard let into else { continue }
                try into.insertTimeRange(range, of: source, at: range.start - origin)
            }
        }
        guard !composition.tracks(withMediaType: .video).isEmpty || !composition.tracks(withMediaType: .audio).isEmpty,
              let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw JoinFailure() }
        do {
            try await export.export(to: output, as: .mp4)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw JoinFailure()
        }
    }
}

/// Bytes fetched across every track, reported as a total that starts from
/// the playlist's bitrate and then follows the segments' real average.
private final class ByteCounter: Sendable {

    private struct State {
        var bytes: Int64 = 0
        var parts = 0
    }

    private let state = Mutex(State())
    private let allParts: Int
    private let report: @Sendable (Int64, Int64) -> Void

    init(parts: Int, estimate: Int64, report: @escaping @Sendable (Int64, Int64) -> Void) {
        allParts = parts
        self.report = report
        report(0, estimate > 0 ? estimate : -1)
    }

    func add(_ count: Int) {
        let (done, total) = state.withLock { state -> (Int64, Int64) in
            state.bytes += Int64(count)
            state.parts += 1
            let projected = state.bytes * Int64(allParts) / Int64(max(state.parts, 1))
            // Never whole before the export has written the file.
            return (state.bytes, max(projected, state.bytes + 1))
        }
        report(done, total)
    }
}

private extension Optional {
    func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        guard let self else { return nil }
        return try await transform(self)
    }
}
