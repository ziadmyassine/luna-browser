//
//  DownloadItem.swift
//  Luna
//
//  One download, plus the three decisions that are pure functions and therefore
//  testable without a network, a web view or a disk (§15.1a, §15.4):
//  what the file is called, where it goes when that name is taken, and whether
//  it is the kind of file we stop and ask about.
//
//  A reference type on purpose: `DownloadManager` hands the same object to
//  every surface showing it, and each re-reads it as the download progresses.
//  `WKDownload` is `@MainActor` in the macOS 26.5 SDK (`WK_SWIFT_UI_ACTOR` on
//  the class), so everything here is too.
//

import AppKit
import BrowserKit
import Foundation
import UniformTypeIdentifiers
import WebKit

/// A download the user can see: live, finished, failed or cancelled.
@MainActor
final class DownloadItem {

    enum State: Equatable {
        case inProgress
        case finished
        /// Resumable when `resumeData` is non-nil.
        case failed(DownloadInterruptReason)
        case cancelled
        /// Stopped with its resume data, by the user or by a quit.
        case paused
        /// Parked with its resume data until one of `DownloadQueue.cap` slots frees.
        case queued
    }

    let id: UUID
    /// The request that started it — what a retry re-issues when there is no
    /// resume data.
    let request: URLRequest?
    /// The page the download came from. Goes into the quarantine record so the
    /// Gatekeeper dialog can say where the file is from (§15.3).
    let pageURL: URL?
    /// The Space the page was in. §15.3's list shows one Space's downloads, for
    /// the same reason its Command Bar shows one Space's history: what you fetch
    /// from an account signed in over here is not the other account's business
    /// (§9.2). Nil only for a download with no session behind it.
    let spaceID: UUID?
    /// The name an extension asked for (`chrome.downloads`), over the server's.
    let requestedName: String?
    let startedAt: Date
    /// The session the page was in: a retry goes back through its cookies and
    /// nobody else's, and a §5.6 window takes its rows with it when it closes.
    private(set) weak var session: BrowserSession?
    /// §5.6. Kept rather than read off `session`, which is weak.
    let isPrivate: Bool

    private(set) var filename: String
    private(set) var destination: URL?
    private(set) var state: State = .inProgress
    /// `WKDownload` conforms to `NSProgressReporting`; this is its `progress`.
    /// The modern `WKDownloadDelegate` has no byte-count callback at all, so
    /// this object is the only source of progress (§15.1a).
    private(set) var progress: Progress?
    private(set) var resumeData: Data?
    /// `destination` plus `.lunadownload`, where WebKit writes until the file
    /// is whole, so nothing truncated ever sits under the real name.
    private(set) var partialURL: URL?
    /// The server's validators, which decide whether the bytes so far may be
    /// continued (`ResumePolicy`).
    private(set) var etag: String?
    private(set) var lastModified: String?
    /// How far it got, for a row that has no live `progress`: a paused one.
    private(set) var bytesReceived: Int64 = 0
    private(set) var totalBytes: Int64 = -1
    /// Where the bytes come from after redirects, which is where a slice
    /// asks. Not kept across a quit: the request's URL redirects there again.
    private(set) var sourceURL: URL?
    /// When the bytes began arriving this time, for the rate `SegmentGate`
    /// judges the next download by.
    private(set) var writingSince: Date?
    /// The server refused ranges of this file, so it stays with WebKit.
    private(set) var staysWithWebKit = false
    /// Whether its start and its finish are thrown at the Downloads button.
    /// Off for a batch, which opens the list once (`DownloadManager.enqueue`).
    var announcesItself = true

    init(
        id: UUID = UUID(),
        request: URLRequest?,
        pageURL: URL?,
        filename: String,
        spaceID: UUID?,
        session: BrowserSession? = nil,
        requestedName: String? = nil,
        startedAt: Date = Date()
    ) {
        self.id = id
        self.startedAt = startedAt
        self.request = request
        self.pageURL = pageURL
        self.filename = filename
        self.spaceID = spaceID
        self.requestedName = requestedName
        self.session = session
        isPrivate = session?.isPrivate ?? false
    }

    /// A row the last run left. Paused when a quit stopped it with resume
    /// data; failed when Luna was not there to stop it, which leaves none, so
    /// Retry starts it again. A request with a body is not kept, so one of
    /// those can only be resumed.
    convenience init(record: DownloadRecord, session: BrowserSession?) {
        var request = URLRequest(url: record.url)
        request.httpMethod = record.method
        if let referer = record.referer { request.setValue(referer, forHTTPHeaderField: "Referer") }
        let destination = URL(filePath: record.destinationPath, directoryHint: .notDirectory)
        self.init(
            id: record.id,
            request: record.method == "GET" ? request : nil,
            pageURL: record.pageURL,
            filename: destination.lastPathComponent,
            spaceID: record.spaceID,
            session: session,
            requestedName: record.requestedName,
            startedAt: record.startedAt
        )
        self.destination = destination
        partialURL = URL(filePath: record.partialPath, directoryHint: .notDirectory)
        etag = record.etag
        lastModified = record.lastModified
        bytesReceived = record.bytesReceived
        totalBytes = record.totalBytes
        resumeData = record.resumeData
        state = switch record.state {
        case .paused where record.resumeData != nil || isResumable: .paused
        case .interrupted: .failed(DownloadInterruptReason(stored: record.reason))
        default: .failed(.crash)
        }
    }

    // MARK: Transitions — only `DownloadManager` drives these.

    func willWrite(to url: URL, partial: URL? = nil, progress: Progress?, response: URLResponse? = nil) {
        destination = url
        partialURL = partial
        filename = url.lastPathComponent
        self.progress = progress
        state = .inProgress
        resumeData = nil
        let http = response as? HTTPURLResponse
        etag = http?.value(forHTTPHeaderField: "ETag")
        lastModified = http?.value(forHTTPHeaderField: "Last-Modified")
        sourceURL = response?.url
        writingSince = Date()
    }

    /// Picked up again from resume data, or from the bytes on disk: WebKit
    /// does not ask for a destination a second time, so the one already
    /// decided stands.
    func resumed(progress: Progress) {
        self.progress = progress
        state = .inProgress
        writingSince = Date()
    }

    /// Ranges were refused: the next start is WebKit's, from the first byte.
    func stayWithWebKit() {
        staysWithWebKit = true
        resumeData = nil
    }

    /// `url` is where the whole file ended up, which is the destination unless
    /// that name was taken while it downloaded.
    func finish(at url: URL? = nil) {
        if let url {
            destination = url
            filename = url.lastPathComponent
        }
        partialURL = nil
        state = .finished
        progress = nil
        openIfSafeAndAsked()
    }

    /// §3.5's "Open safe files after downloading", and the reason it is a
    /// setting rather than a policy: it defaults off, which is the opposite
    /// of what Safari ships, because it is the single behaviour named most
    /// often in macOS malware write-ups.
    ///
    /// "Safe" is `DownloadRisk`'s definition, not a second one: anything that
    /// would have stopped and asked on the way in never opens by itself on the
    /// way out. The open goes through `NSWorkspace`, so the quarantine flag
    /// `DownloadManager` wrote is still what Gatekeeper reads.
    private func openIfSafeAndAsked() {
        guard UserDefaults.standard.bool(forKey: DownloadDestination.autoOpenKey),
              !DownloadRisk.isRisky(filename: filename),
              let destination, isOnDisk
        else { return }
        NSWorkspace.shared.open(destination)
    }

    func fail(_ error: any Error, resumeData: Data?) {
        fail(DownloadInterruptReason(error: error), resumeData: resumeData)
    }

    func fail(_ reason: DownloadInterruptReason, resumeData: Data?) {
        // A user-cancelled download is not a failure to show in red.
        state = reason == .user ? .cancelled : .failed(reason)
        keepProgress(resumeData: resumeData)
    }

    /// Parked until a slot frees, by `DownloadManager`.
    func queue(resumeData: Data?) {
        state = .queued
        keepProgress(resumeData: resumeData)
    }

    func pause(resumeData: Data?) {
        state = .paused
        keepProgress(resumeData: resumeData)
    }

    private func keepProgress(resumeData: Data?) {
        if let progress {
            bytesReceived = progress.completedUnitCount
            totalBytes = progress.totalUnitCount
        }
        self.resumeData = resumeData
        progress = nil
    }

    /// Back to `.inProgress` for a retry. `resumeData` is kept: the retry is
    /// what consumes it, and it must survive until then.
    func restart() {
        state = .inProgress
    }

    /// The bytes so far cannot be used: the next try starts from nothing.
    func discardResumeData() {
        resumeData = nil
    }

    /// Running or waiting to: not something Clear takes away.
    var isLive: Bool {
        state == .inProgress || state == .queued
    }

    /// Whether the bytes so far can be continued, by the server's validators.
    var isResumable: Bool {
        ResumePolicy.decide(etag: etag, lastModified: lastModified) == .resume
    }

    /// True when the file is on disk and can be opened or revealed.
    var isOnDisk: Bool {
        guard state == .finished, let destination else { return false }
        return FileManager.default.fileExists(atPath: destination.path)
    }

    /// Retry is offered for anything that did not finish — resume data makes it
    /// cheap, `request` makes it possible at all.
    var canRetry: Bool {
        switch state {
        case .failed, .cancelled, .paused: resumeData != nil || request != nil
        case .inProgress, .finished, .queued: false
        }
    }

    /// The VoiceOver sentence for this row. A download that exists only as an
    /// animation is invisible to a screen reader (§21.1), so state is spelled
    /// out in words rather than implied by a glyph or a colour.
    var accessibilityLabel: String {
        switch state {
        case .finished: return String(localized: "\(filename), download complete")
        case .inProgress:
            let percent = progress.map { Int($0.fractionCompleted * 100) }
            return percent.map { String(localized: "\(filename), downloading, \($0) percent") }
                ?? String(localized: "\(filename), downloading")
        case let .failed(reason): return String(localized: "\(filename), download failed: \(reason.line)")
        case .cancelled: return String(localized: "\(filename), download cancelled")
        case .paused: return String(localized: "\(filename), download paused")
        case .queued: return String(localized: "\(filename), waiting for other downloads")
        }
    }

    /// The file-type icon for §5's 34 pt slot. Uses the real file once it
    /// exists so a PDF looks like that PDF, and falls back to the type.
    ///
    /// Cached per file or type, because the list re-reads it for every row on
    /// every progress refresh and `NSWorkspace` builds a new image each time.
    var icon: NSImage {
        let onDisk = destination.flatMap { isOnDisk ? $0.path : nil }
        let key = onDisk.map { "file:" + $0 } ?? "type:" + (filename as NSString).pathExtension
        if let cachedIcon, cachedIcon.key == key { return cachedIcon.image }
        let image: NSImage
        if let onDisk {
            image = NSWorkspace.shared.icon(forFile: onDisk)
        } else {
            let type = UTType(filenameExtension: (filename as NSString).pathExtension)
            image = NSWorkspace.shared.icon(for: type ?? .data)
        }
        cachedIcon = (key, image)
        return image
    }

    private var cachedIcon: (key: String, image: NSImage)?
}

// MARK: - Where the bytes land

/// The destination decision, as pure functions (§15.1a). `exists` is injected
/// so the uniquifier can be tested without writing to `~/Downloads`.
enum DownloadDestination {

    /// §3.5's "Save files to". Settings writes a path here; nothing else does.
    static let directoryKey = "downloads.directory"
    /// §3.5's "Open safe files after downloading". Read by `DownloadItem.finish()`.
    static let autoOpenKey = "downloads.autoOpen"
    /// §3.5's "Ask where to save each download".
    static let askKey = "downloads.askEachTime"
    /// The folder the last save panel ended in, where the next one starts.
    static let lastAskedKey = "downloads.lastAskedDirectory"

    /// Where the bytes land: the user's folder if they picked one and it is
    /// still writable, otherwise `~/Downloads`.
    ///
    /// The writability check is not belt-and-braces. The folder is chosen once
    /// and used for months; by the time it is an ejected volume or a deleted
    /// directory, WebKit's only answer is a download that fails with an error
    /// nobody connects to a setting. Falling back is the safe half — Settings
    /// owns the visible half, and refuses to store a folder that fails this.
    static var folder: URL {
        if let path = UserDefaults.standard.string(forKey: directoryKey), !path.isEmpty {
            let chosen = URL(filePath: path, directoryHint: .isDirectory)
            if isWritable(chosen) { return chosen }
        }
        return systemDownloads
    }

    /// Where a file called `name` goes, worked out off the main thread.
    ///
    /// Luna is signed ad hoc, so after a rebuild macOS asks again before Luna
    /// may write into `~/Downloads`. WebKit's own check comes on the main
    /// thread once the destination is returned, and it waited there for the
    /// answer: the window beach-balled for as long as the prompt was up,
    /// measured at 40 s. Reading the folder here asks the question first, on a
    /// thread nothing else is waiting on, and WebKit finds it answered.
    /// Creating a file in it was tried and does not ask.
    static func resolve(_ name: String) async -> URL {
        await Task.detached(priority: .userInitiated) {
            let folder = folder
            if let listing = opendir(folder.path(percentEncoded: false)) {
                _ = readdir(listing)
                closedir(listing)
            }
            // A name is taken by a file or by another download's partial.
            let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
            return unique(
                folder.appending(path: name, directoryHint: .notDirectory),
                exists: { exists($0) || exists(partial(for: $0)) }
            )
        }.value
    }

    /// Where a file called `name` goes: `ask`ed of the user when §3.5 says
    /// to, otherwise `resolve`d without a word. Nil is a cancelled panel,
    /// which WebKit takes as cancelling the download before a byte is written.
    ///
    /// `ask` gets the name and the folder to start in, and is the seam that
    /// keeps the save panel out of the tests.
    @MainActor
    static func decide(_ name: String, ask: (_ name: String, _ folder: URL) async -> URL?) async -> URL? {
        guard UserDefaults.standard.bool(forKey: askKey) else { return await resolve(name) }
        let last = UserDefaults.standard.string(forKey: lastAskedKey)
            .map { URL(filePath: $0, directoryHint: .isDirectory) }
        let start = last.flatMap { isWritable($0) ? $0 : nil } ?? folder
        guard let chosen = await ask(name, start) else { return nil }
        UserDefaults.standard.set(
            chosen.deletingLastPathComponent().path(percentEncoded: false),
            forKey: lastAskedKey
        )
        // The panel has already asked whether to replace an existing file,
        // and WebKit fails a download whose destination exists. Its
        // `.lunadownload` may be another download's bytes, so that one is left
        // to `DownloadManager.claim`.
        try? FileManager.default.removeItem(at: chosen)
        return chosen
    }

    /// Where WebKit writes a download bound for `destination` until it is
    /// whole: beside it, under a name that says it is unfinished.
    static func partial(for destination: URL) -> URL {
        destination.deletingLastPathComponent()
            .appending(path: destination.lastPathComponent + ".lunadownload", directoryHint: .notDirectory)
    }

    /// `~/Downloads`, created if the user deleted it.
    static var systemDownloads: URL {
        let manager = FileManager.default
        if let url = try? manager.url(
            for: .downloadsDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) {
            return url
        }
        return manager.homeDirectoryForCurrentUser.appending(path: "Downloads", directoryHint: .isDirectory)
    }

    /// Whether Luna can actually write into `url` — tested by writing, not by
    /// asking.
    ///
    /// `FileManager.isWritableFile(atPath:)` reads the POSIX mode bits and
    /// nothing else, so it answers true for `~/Desktop` and `~/Documents`
    /// while TCC is still refusing the write. Luna is unsandboxed (D8), so
    /// there is no security-scoped bookmark to restore and no entitlement to
    /// check — creating and deleting a dot-file is the only check that agrees
    /// with what the download will do.
    static func isWritable(_ url: URL) -> Bool {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return false }
        let probe = url.appending(path: ".luna-write-test-\(UUID().uuidString)", directoryHint: .notDirectory)
        guard manager.createFile(atPath: probe.path(percentEncoded: false), contents: nil) else { return false }
        try? manager.removeItem(at: probe)
        return true
    }

    /// Makes a server-supplied filename safe to write.
    ///
    /// Every clause here is an attack, not a tidy-up: a `/` escapes the
    /// downloads folder, a NUL truncates the path C-side, a leading `.` hides
    /// the file from the user who just downloaded it, and a name over the
    /// 255-byte limit fails the write outright.
    static func sanitize(_ suggested: String) -> String {
        var name = suggested
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        name = (name as NSString).lastPathComponent
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = fallbackName }

        // 255 bytes, not characters: the limit is the filesystem's.
        let maxBytes = 255
        if name.utf8.count > maxBytes {
            let ext = (name as NSString).pathExtension
            let suffix = ext.isEmpty ? "" : "." + ext
            var base = (name as NSString).deletingPathExtension
            while base.utf8.count + suffix.utf8.count > maxBytes { base.removeLast() }
            name = base + suffix
        }
        return name
    }

    /// Finder's convention: `report.pdf`, `report 2.pdf`, `report 3.pdf`.
    /// Never overwrites — WebKit requires a destination that does not exist.
    static func unique(_ url: URL, exists: (URL) -> Bool) -> URL {
        guard exists(url) else { return url }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        // Two is where Finder starts; the cap is a stop, not a policy — a
        // thousand collisions on one name means something else is wrong.
        for index in 2...1000 {
            let suffix = ext.isEmpty ? "" : "." + ext
            let candidate = folder.appending(path: "\(base) \(index)\(suffix)", directoryHint: .notDirectory)
            if !exists(candidate) { return candidate }
        }
        return folder.appending(path: "\(base)-\(UUID().uuidString)", directoryHint: .notDirectory)
    }

    static let fallbackName = "download"
}

// MARK: - §15.4 — the files worth stopping for

/// Whether a file should be confirmed before it is written.
///
/// Deliberately narrow. Warning about every `.zip` trains the user to click
/// through, which is worse than not warning at all — so this is the set macOS
/// itself treats as launchable code.
enum DownloadRisk {

    /// Types that run when you double-click them.
    private static var executableTypes: [UTType] {
        [.executable, .unixExecutable, .applicationBundle, .application, .shellScript, .diskImage]
    }

    /// Installer packages have no `UTType` constant on macOS, and both `.pkg`
    /// and `.mpkg` resolve to this one identifier (verified against the live
    /// type database, not assumed).
    private static let riskyIdentifiers: Set<String> = ["com.apple.installer-package-archive"]

    static func isRisky(filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        if riskyIdentifiers.contains(type.identifier) { return true }
        if type.supertypes.contains(where: { riskyIdentifiers.contains($0.identifier) }) { return true }
        return executableTypes.contains { type.conforms(to: $0) }
    }
}
