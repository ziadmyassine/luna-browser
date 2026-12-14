//
//  SegmentedDownload.swift
//  Luna
//
//  One file fetched as `Range` requests outside WebKit: three slices for the
//  opt-in fast path (`SegmentGate`), or one slice that continues the bytes a
//  crash left on disk. Every request carries `If-Range`, so a file that
//  changed on the server answers 200 and is handed back to WebKit whole
//  rather than spliced from two versions.
//
//  Each slice writes its own file and they are joined once all are whole.
//  That is what makes a pause, a quit or a crash resumable with nothing
//  recorded but the total: slice boundaries come from `SegmentGate.slices`,
//  and each file's size is how far its slice got. Slice 0 writes the
//  `.lunadownload` partial itself, so a single-slice append is the same code.
//

import Foundation
import Synchronization
import WebKit

@MainActor
final class SegmentedDownload {

    struct Slice: Sendable, Equatable {
        let index: Int
        /// The bytes of the file this slice is.
        let range: Range<Int64>
        /// How many of them are on disk.
        var received: Int64
        let file: URL

        var isWhole: Bool { received >= Int64(range.count) }
    }

    enum Outcome: Equatable {
        case finished
        case failed(DownloadInterruptReason)
        /// The server would not serve ranges of this version of the file.
        /// WebKit starts it again.
        case refused
    }

    /// Byte totals for the row, Finder and the Dock, updated on the main actor.
    let progress: Progress
    let slices: [Slice]
    private let total: Int64
    private let partial: URL
    private var session: URLSession?
    private var sink: SliceSink?
    private var running: Set<Int> = []
    /// The first slice to stop decides how the whole download ends.
    private var outcome: Outcome?
    private var onStopped: (() -> Void)?
    private let onEnd: (Outcome) -> Void

    init(total: Int64, partial: URL, slices: [Slice], onEnd: @escaping (Outcome) -> Void) {
        self.total = total
        self.partial = partial
        self.slices = slices
        self.onEnd = onEnd
        progress = Progress(totalUnitCount: total)
        progress.completedUnitCount = slices.reduce(0) { $0 + $1.received }
    }

    // MARK: Where the slices are on disk

    /// A fresh start: every slice empty, its file created so a pause before
    /// its first byte still leaves the layout readable.
    static func fresh(partial: URL, total: Int64) -> [Slice] {
        let slices = SegmentGate.slices(length: total).enumerated().map { index, range in
            Slice(index: index, range: range, received: 0, file: file(index, of: partial))
        }
        for slice in slices {
            FileManager.default.createFile(atPath: slice.file.path(percentEncoded: false), contents: nil)
        }
        return slices
    }

    /// What is on disk for `partial`, or nil when there is nothing to
    /// continue or it does not add up. Slice files beside the partial mean
    /// `SegmentGate.slices`' layout; none means one slice, the partial.
    static func onDisk(partial: URL, total: Int64) -> [Slice]? {
        guard total > 0 else { return nil }
        let extra = (1 ..< SegmentGate.requests).map { file($0, of: partial) }
        let layout = extra.contains(where: exists) ? SegmentGate.slices(length: total) : [0 ..< total]
        let slices = layout.enumerated().map { index, range in
            let url = file(index, of: partial)
            return Slice(index: index, range: range, received: size(of: url), file: url)
        }
        guard slices.allSatisfy({ $0.received <= Int64($0.range.count) }),
              slices.contains(where: { $0.received > 0 })
        else { return nil }
        return slices
    }

    /// Slice 0 is the partial; the others sit beside it, hidden.
    static func file(_ index: Int, of partial: URL) -> URL {
        guard index > 0 else { return partial }
        return partial.deletingLastPathComponent()
            .appending(path: ".\(partial.lastPathComponent).\(index)", directoryHint: .notDirectory)
    }

    /// The partial and every slice file beside it.
    static func remove(partial: URL) {
        for index in 0 ..< SegmentGate.requests { try? FileManager.default.removeItem(at: file(index, of: partial)) }
    }

    nonisolated private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    nonisolated private static func size(of url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: Running

    /// - Parameters:
    ///   - headers: what WebKit would have sent besides the cookies: the
    ///     user agent and the Referer.
    ///   - validator: the ETag, or the Last-Modified date, for `If-Range`.
    ///   - store: the jar of the item's Space, whose cookies go with every slice.
    func start(from source: URL, headers: [String: String], validator: String, store: WKWebsiteDataStore) {
        Task { @MainActor in
            let cookies = await store.cookies(for: source)
            var headers = headers.merging(HTTPCookie.requestHeaderFields(with: cookies)) { _, cookie in cookie }
            headers["If-Range"] = validator
            // A compressed range counts bytes URLSession would hand back decoded.
            headers["Accept-Encoding"] = "identity"
            run(from: source, headers: headers)
        }
    }

    private func run(from source: URL, headers: [String: String]) {
        guard outcome == nil, onStopped == nil else { return }
        let pending = slices.filter { !$0.isWhole }
        let sink = SliceSink(slices: pending, total: total) { [weak self] event in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(event) }
            }
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        let session = URLSession(configuration: Self.configuration, delegate: sink, delegateQueue: queue)
        self.session = session
        self.sink = sink
        guard !pending.isEmpty else { return finish(.finished) }
        for slice in pending {
            var request = URLRequest(url: source)
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            request.setValue("bytes=\(slice.range.lowerBound + slice.received)-\(slice.range.upperBound - 1)", forHTTPHeaderField: "Range")
            let task = session.dataTask(with: request)
            task.taskDescription = String(slice.index)
            running.insert(slice.index)
            task.resume()
        }
    }

    /// For a fetch outside WebKit: the Space's cookies are sent by hand, and
    /// nothing is stored or cached. A video grab's segments go the same way.
    nonisolated static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration
    }

    /// Stops every slice keeping what is on disk. `done` runs once the last
    /// write has landed, so whatever starts next does not race it.
    func stop(then done: @escaping () -> Void) {
        guard outcome == nil else { return done() }
        onStopped = done
        guard let session else { return stopped() }
        session.invalidateAndCancel()
    }

    private func handle(_ event: SliceSink.Event) {
        switch event {
        case .progressed:
            let bytes = sink?.takeUnwritten() ?? 0
            progress.completedUnitCount = min(total, progress.completedUnitCount + bytes)
        case let .ended(index, result):
            running.remove(index)
            if onStopped == nil { settle(result) }
        case .invalidated:
            session = nil
            if onStopped != nil { stopped() } else if let outcome { ended(outcome) }
        }
    }

    private func settle(_ result: SliceSink.Result) {
        switch result {
        case .whole: if running.isEmpty { finish(.finished) }
        case .refused: finish(.refused)
        case let .failed(reason): finish(.failed(reason))
        case .cancelled: break
        }
    }

    /// Settles the outcome and lets the session drain; it is delivered once
    /// the last slice has closed its file.
    private func finish(_ outcome: Outcome) {
        guard self.outcome == nil else { return }
        self.outcome = outcome
        guard let session else { return ended(outcome) }
        if outcome == .finished { session.finishTasksAndInvalidate() } else { session.invalidateAndCancel() }
    }

    private func stopped() {
        let done = onStopped
        onStopped = nil
        outcome = .failed(.user)
        done?()
    }

    private func ended(_ outcome: Outcome) {
        guard outcome == .finished else { return onEnd(outcome) }
        let slices = slices
        let partial = partial
        let total = total
        Task { @MainActor in
            let joined = await Task.detached(priority: .userInitiated) {
                Self.join(slices, into: partial, total: total)
            }.value
            progress.completedUnitCount = total
            onEnd(joined ? .finished : .failed(.file))
        }
    }

    /// Appends slices 1… onto the partial, in order, and checks the result is
    /// the whole file. The slice files go once they are in.
    nonisolated private static func join(_ slices: [Slice], into partial: URL, total: Int64) -> Bool {
        guard let first = slices.first, size(of: partial) == Int64(first.range.count) else { return false }
        do {
            let output = try FileHandle(forWritingTo: partial)
            defer { try? output.close() }
            try output.seekToEnd()
            for slice in slices.dropFirst() {
                guard size(of: slice.file) == Int64(slice.range.count) else { return false }
                let input = try FileHandle(forReadingFrom: slice.file)
                defer { try? input.close() }
                while let chunk = try input.read(upToCount: 8 * 1024 * 1024), !chunk.isEmpty {
                    try output.write(contentsOf: chunk)
                }
            }
        } catch {
            return false
        }
        for slice in slices.dropFirst() { try? FileManager.default.removeItem(at: slice.file) }
        return size(of: partial) == total
    }
}

// MARK: - The URLSession side

/// The data delegate. It runs on the session's own serial queue, writes each
/// slice to its file there, and tells the main actor in `Event`s. Its state
/// sits behind a `Mutex`, which is what makes it `Sendable` without an
/// unchecked claim.
final class SliceSink: NSObject, URLSessionDataDelegate, Sendable {

    enum Result: Sendable {
        case whole
        case refused
        case failed(DownloadInterruptReason)
        case cancelled
    }

    enum Event: Sendable {
        /// Bytes were written; `takeUnwritten` says how many, gathering
        /// every chunk since the last hop into one.
        case progressed
        case ended(Int, Result)
        /// Every slice has closed its file.
        case invalidated
    }

    private struct Track {
        var handle: FileHandle?
        var written: Int64 = 0
        var result: Result?
        /// Suspended for the speed limit until this uptime.
        var heldUntil: TimeInterval = 0
    }

    private struct State {
        var tracks: [Int: Track] = [:]
        var unreported: Int64 = 0
        var isReportPending = false
    }

    private let slices: [Int: SegmentedDownload.Slice]
    private let total: Int64
    private let state = Mutex(State())
    private let send: @Sendable (Event) -> Void

    /// Every segmented download draws on one bucket: the limit is Luna's, not
    /// each file's.
    private static let limiter = Mutex(TokenBucket(bytesPerSecond: 0, at: ProcessInfo.processInfo.systemUptime))

    static var limiterState: TokenBucket { limiter.withLock { $0 } }

    init(slices: [SegmentedDownload.Slice], total: Int64, send: @escaping @Sendable (Event) -> Void) {
        self.slices = Dictionary(uniqueKeysWithValues: slices.map { ($0.index, $0) })
        self.total = total
        self.send = send
    }

    private func slice(of task: URLSessionTask) -> SegmentedDownload.Slice? {
        task.taskDescription.flatMap(Int.init).flatMap { slices[$0] }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let slice = slice(of: dataTask) else { return completionHandler(.cancel) }
        let verdict = Self.check(response, for: slice, total: total)
        var handle: FileHandle?
        if verdict == nil {
            handle = try? FileHandle(forWritingTo: slice.file)
            _ = try? handle?.seekToEnd()
        }
        let result: Result? = verdict ?? (handle == nil ? .failed(.file) : nil)
        state.withLock { $0.tracks[slice.index] = Track(handle: handle, result: result) }
        completionHandler(result == nil ? .allow : .cancel)
    }

    /// Nil for a 206 that is exactly the bytes asked for. Anything else is a
    /// server that does not do ranges of this file after all, which WebKit
    /// gets back; a 5xx is the server failing, which keeps the bytes for Retry.
    private static func check(_ response: URLResponse, for slice: SegmentedDownload.Slice, total: Int64) -> Result? {
        guard let http = response as? HTTPURLResponse else { return .failed(.server(nil)) }
        if http.statusCode >= 500 { return .failed(.server(http.statusCode)) }
        let start = slice.range.lowerBound + slice.received
        let expected = "bytes \(start)-\(slice.range.upperBound - 1)/\(total)"
        guard http.statusCode == 206, http.value(forHTTPHeaderField: "Content-Range") == expected else { return .refused }
        return nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let slice = slice(of: dataTask) else { return }
        let (failed, hop) = state.withLock { state -> (Bool, Bool) in
            guard let handle = state.tracks[slice.index]?.handle else { return (true, false) }
            do {
                try handle.write(contentsOf: data)
            } catch {
                state.tracks[slice.index]?.result = .failed(.file)
                return (true, false)
            }
            state.tracks[slice.index]?.written += Int64(data.count)
            state.unreported += Int64(data.count)
            defer { state.isReportPending = true }
            return (false, !state.isReportPending)
        }
        if failed { return dataTask.cancel() }
        if hop { send(.progressed) }
        throttle(dataTask, slice: slice.index, after: data.count)
    }

    /// Bytes written since the last call. One hop to the main actor is
    /// pending at a time, so a fast connection's chunks arrive as one count.
    func takeUnwritten() -> Int64 {
        state.withLock { state in
            defer {
                state.unreported = 0
                state.isReportPending = false
            }
            return state.unreported
        }
    }

    /// Chunks already buffered still arrive after `suspend()`, each adding to
    /// the wait. So a held slice's deadline is extended rather than a second
    /// resume scheduled: the first resume, timed for the first chunk, let the
    /// test run 24 % over its limit.
    private func throttle(_ task: URLSessionDataTask, slice index: Int, after bytes: Int) {
        let limit = Double(UserDefaults.standard.integer(forKey: SegmentGate.speedLimitKey))
        guard limit > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let wait = Self.limiter.withLock { bucket in
            bucket.setRate(limit, at: now)
            return bucket.take(bytes, at: now)
        }
        guard wait > 0 else { return }
        let isHeld = state.withLock { state -> Bool in
            let until = state.tracks[index]?.heldUntil ?? 0
            state.tracks[index]?.heldUntil = max(until, now + wait)
            return until > now
        }
        guard !isHeld else { return }
        task.suspend()
        release(task, slice: index, after: wait)
    }

    private func release(_ task: URLSessionDataTask, slice index: Int, after wait: TimeInterval) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + wait) { [self] in
            let left = state.withLock { ($0.tracks[index]?.heldUntil ?? 0) - ProcessInfo.processInfo.systemUptime }
            if left > 0.001 { release(task, slice: index, after: left) } else { task.resume() }
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(Self.redirect(request, from: task))
    }

    /// Redirects keep the Space's cookies only on the same host and scheme;
    /// anywhere else, or down to plain http where a `Secure` cookie would be
    /// read in transit, the request goes on without them.
    static func redirect(_ request: URLRequest, from task: URLSessionTask) -> URLRequest {
        var request = request
        let original = task.originalRequest?.url
        if request.url?.host() != original?.host() || request.url?.scheme != original?.scheme {
            request.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        return request
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let slice = slice(of: task) else { return }
        let track = state.withLock { state in
            let track = state.tracks[slice.index]
            try? track?.handle?.close()
            state.tracks[slice.index]?.handle = nil
            return track
        }
        let result: Result = if let decided = track?.result {
            decided
        } else if let error {
            (error as NSError).code == NSURLErrorCancelled ? .cancelled : .failed(DownloadInterruptReason(error: error))
        } else if (track?.written ?? 0) == Int64(slice.range.count) - slice.received {
            .whole
        } else {
            .failed(.network)
        }
        send(.progressed)
        send(.ended(slice.index, result))
    }

    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: (any Error)?) {
        send(.invalidated)
    }
}
