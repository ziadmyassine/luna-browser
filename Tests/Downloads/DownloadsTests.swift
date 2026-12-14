//
//  DownloadsTests.swift
//  LunaTests
//
//  The three pieces of the downloads feature that are decisions rather than
//  drawing: what a server-supplied filename becomes, where it goes when that
//  name is taken, and which types stop and ask (§15.4).
//
//  Every one of them is a rule about a hostile input that arrives once in a
//  thousand downloads and is unreviewable by eye when it does. §5.0's arc is
//  the same argument about geometry, and lives in `DownloadFlightTests`.
//
//  At the end, the one piece of §5.0's list that is behaviour: a list a
//  download opened does not stand between the page and the next click, and
//  that click still closes it.
//

import XCTest
@testable import Luna

final class DownloadDestinationTests: XCTestCase {

    /// Separators are flattened, not dropped. Both rules are equally safe — nothing
    /// escapes `~/Downloads` either way — but flattening keeps the server's intent
    /// visible: a legitimate `invoices/2026/march.pdf` stays informative, and a
    /// hostile `../../etc/passwd` lands as something visibly odd rather than as a
    /// plausible-looking `passwd`. Taking the basename would do the opposite on both.
    func testSanitizeFlattensPathsRatherThanTakingTheBasename() {
        XCTAssertEqual(DownloadDestination.sanitize("../../etc/passwd"), "_.._etc_passwd")
        XCTAssertEqual(DownloadDestination.sanitize("a/b/c.pdf"), "a_b_c.pdf")
        // What actually matters: the result is a single path component.
        for hostile in ["../../etc/passwd", "a/b/c.pdf", "/etc/shadow", "..", "./../x"] {
            let name = DownloadDestination.sanitize(hostile)
            XCTAssertFalse(name.contains("/"), "\(hostile) -> \(name) still contains a separator")
            XCTAssertFalse(name.hasPrefix("."), "\(hostile) -> \(name) is hidden or relative")
        }
    }

    func testSanitizeStripsNullBytesAndLeadingDots() {
        XCTAssertEqual(DownloadDestination.sanitize("re\0port.pdf"), "report.pdf")
        XCTAssertEqual(DownloadDestination.sanitize("...hidden.pdf"), "hidden.pdf")
    }

    func testSanitizeNeverReturnsAnEmptyName() {
        XCTAssertEqual(DownloadDestination.sanitize(""), DownloadDestination.fallbackName)
        XCTAssertEqual(DownloadDestination.sanitize("   "), DownloadDestination.fallbackName)
        XCTAssertEqual(DownloadDestination.sanitize("..."), DownloadDestination.fallbackName)
    }

    func testSanitizeClampsToTheFilesystemByteLimit() {
        let name = String(repeating: "é", count: 400) + ".pdf"
        let result = DownloadDestination.sanitize(name)
        XCTAssertLessThanOrEqual(result.utf8.count, 255)
        XCTAssertTrue(result.hasSuffix(".pdf"), "the extension must survive the clamp")
    }

    func testUniqueFollowsFinderNumbering() {
        let folder = URL(fileURLWithPath: "/tmp")
        let taken: Set<String> = ["/tmp/report.pdf", "/tmp/report 2.pdf"]
        let result = DownloadDestination.unique(folder.appending(path: "report.pdf")) {
            taken.contains($0.path)
        }
        XCTAssertEqual(result.lastPathComponent, "report 3.pdf")
    }

    func testUniqueLeavesAFreeNameAlone() {
        let url = URL(fileURLWithPath: "/tmp/report.pdf")
        XCTAssertEqual(DownloadDestination.unique(url) { _ in false }, url)
    }

    func testUniqueHandlesNamesWithNoExtension() {
        let url = URL(fileURLWithPath: "/tmp/archive")
        let result = DownloadDestination.unique(url) { $0.path == "/tmp/archive" }
        XCTAssertEqual(result.lastPathComponent, "archive 2")
    }

    /// `resolve` is the off-main-thread route WebKit's destination now takes;
    /// it lands in the chosen folder and still steps round a taken name.
    func testResolveLandsInTheChosenFolderUnderAFreeName() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "luna-downloads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults.standard
        let chosen = defaults.object(forKey: DownloadDestination.directoryKey)
        defaults.set(folder.path, forKey: DownloadDestination.directoryKey)
        defer {
            defaults.set(chosen, forKey: DownloadDestination.directoryKey)
            try? FileManager.default.removeItem(at: folder)
        }

        let first = await DownloadDestination.resolve("moon.zip")
        XCTAssertEqual(first.standardizedFileURL, folder.appending(path: "moon.zip").standardizedFileURL)
        try Data().write(to: first)
        let second = await DownloadDestination.resolve("moon.zip")
        XCTAssertEqual(second.lastPathComponent, "moon 2.zip")
    }

    /// The save panel only asks about the finished file. A name it is given
    /// that a paused download is still writing to leaves that download's
    /// bytes alone, and the new one takes Finder's next number.
    @MainActor
    func testAChosenNameAPausedDownloadIsWritingToKeepsItsBytes() async throws {
        let previous = UserDefaults.standard.object(forKey: DownloadDestination.askKey)
        defer { UserDefaults.standard.set(previous, forKey: DownloadDestination.askKey) }
        UserDefaults.standard.set(true, forKey: DownloadDestination.askKey)
        let folder = URL.temporaryDirectory.appending(path: "luna-claim-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let chosen = folder.appending(path: "moon.zip", directoryHint: .notDirectory)
        let partial = DownloadDestination.partial(for: chosen)
        try Data("half".utf8).write(to: partial)
        let manager = DownloadManager()
        let paused = DownloadItem(request: nil, pageURL: nil, filename: "moon.zip", spaceID: nil)
        paused.willWrite(to: chosen, partial: partial, progress: nil)
        paused.pause(resumeData: nil)
        manager.add(paused)
        let fresh = DownloadItem(request: nil, pageURL: nil, filename: "moon.zip", spaceID: nil)

        let decided = await DownloadDestination.decide("moon.zip") { _, _ in chosen }
        let destination = manager.claim(try XCTUnwrap(decided), for: fresh)

        XCTAssertTrue(FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)), "the paused download lost its bytes")
        XCTAssertNotEqual(destination, chosen)
    }

    /// A download link that redirects to another site: WebKit cancels the
    /// download before it has a file and fetches the file as a new one. That
    /// first download leaves no row; a real failure, or one after bytes
    /// arrived, still does.
    @MainActor
    func testADownloadCancelledBeforeItHadAFileLeavesNoRow() {
        let cancelled = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        let item = DownloadItem(request: nil, pageURL: nil, filename: "DownloadRedirect.ashx", spaceID: nil)
        XCTAssertTrue(DownloadManager.wasHandedOff(item, error: cancelled))
        XCTAssertFalse(DownloadManager.wasHandedOff(item, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
        item.willWrite(to: URL(filePath: "/tmp/moon.zip"), progress: nil)
        XCTAssertFalse(DownloadManager.wasHandedOff(item, error: cancelled))
    }
}

final class DownloadRiskTests: XCTestCase {

    func testExecutableTypesWarn() {
        for name in ["Installer.dmg", "Setup.pkg", "Tool.app", "run.sh", "thing.command"] {
            XCTAssertTrue(DownloadRisk.isRisky(filename: name), "\(name) should warn (§15.4)")
        }
    }

    func testOrdinaryDownloadsDoNot() {
        // Warning about every archive trains the user to click through, which
        // is worse than not warning at all.
        for name in ["statement.pdf", "photo.png", "bundle.zip", "notes.txt", "data.csv", "noextension"] {
            XCTAssertFalse(DownloadRisk.isRisky(filename: name), "\(name) should not warn")
        }
    }
}

/// §5.0's list, opened by a download rather than by a press. The page stays
/// the user's while it is up: a click on the next file's link has to reach
/// that link instead of closing the list.
@MainActor
final class DownloadsAnnounceTests: XCTestCase {

    private func window() -> (NSWindow, NSView) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1070, height: 801),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        let anchor = NSView(frame: NSRect(x: 20, y: 20, width: 28, height: 28))
        window.contentView?.addSubview(anchor)
        return (window, anchor)
    }

    /// The middle of the window, well clear of the list standing on a button
    /// in the corner.
    private let onThePage = NSPoint(x: 700, y: 500)

    func testAListADownloadOpenedLetsThePageTakeTheClick() {
        let (window, anchor) = window()
        let controller = DownloadsPanelController(manager: DownloadManager())
        controller.announce(in: window, from: anchor, edge: .above)
        let sheet = try? XCTUnwrap(controller.presented)
        sheet?.layoutSubtreeIfNeeded()
        XCTAssertNil(sheet?.hitTest(onThePage), "the sheet is still eating the click on the page")
        XCTAssertNotNil(sheet?.hitTest(NSPoint(x: sheet?.body.frame.midX ?? 0, y: sheet?.body.frame.midY ?? 0)))
        controller.dismiss()
    }

    /// It still closes on a click beside it — anywhere but the list and the
    /// button, which toggles it by itself.
    func testAClickBesideTheListClosesItAndTheButtonIsSpared() throws {
        let (window, anchor) = window()
        let controller = DownloadsPanelController(manager: DownloadManager())
        controller.announce(in: window, from: anchor, edge: .above)
        let sheet = try XCTUnwrap(controller.presented)
        sheet.layoutSubtreeIfNeeded()
        func click(_ point: NSPoint, in view: NSView) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: view.convert(point, to: nil),
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
        }
        let spared: [NSView?] = [sheet.body, anchor]
        let body = sheet.body.bounds
        XCTAssertTrue(PopoutController.lands(try click(onThePage, in: sheet), outside: spared))
        XCTAssertFalse(PopoutController.lands(try click(NSPoint(x: body.midX, y: body.midY), in: sheet.body), outside: spared))
        XCTAssertFalse(PopoutController.lands(try click(NSPoint(x: 14, y: 14), in: anchor), outside: spared))
        controller.dismiss()
    }

    /// A list the user opened keeps the ordinary rule: a click beside it
    /// closes it and goes no further.
    func testAListOpenedWithTheButtonStillCatchesTheClick() {
        let (window, anchor) = window()
        let controller = DownloadsPanelController(manager: DownloadManager())
        controller.toggle(in: window, from: anchor, edge: .above)
        controller.presented?.layoutSubtreeIfNeeded()
        XCTAssertTrue(controller.presented?.hitTest(onThePage) === controller.presented)
        controller.dismiss()
    }

    /// The icon is looked up once, not on every progress refresh.
    func testTheIconIsReadOnce() {
        let item = DownloadItem(request: nil, pageURL: nil, filename: "report.pdf", spaceID: nil)
        XCTAssertTrue(item.icon === item.icon)
    }
}

@MainActor
final class DownloadsRowTests: XCTestCase {

    /// §15.3's trailing glyph follows the row's state: a live or waiting
    /// download offers Pause, a paused one Resume, a failed one Retry.
    func testTheTrailingGlyphPausesAndResumes() {
        func glyph(_ item: DownloadItem) -> RowGlyphView { DownloadsPanelRowView(item: item).trailingGlyph }
        let live = DownloadItem(request: URLRequest(url: URL(string: "https://example.com/big.bin")!), pageURL: nil, filename: "big.bin", spaceID: nil)
        live.willWrite(to: URL(filePath: "/tmp/big.bin"), progress: nil)
        XCTAssertFalse(glyph(live).isHidden, "a live download offers nothing to press")
        XCTAssertEqual(glyph(live).accessibilityLabel(), "Pause")
        XCTAssertNotNil(glyph(live).image, "no such symbol")

        live.pause(resumeData: Data([1]))
        XCTAssertEqual(glyph(live).accessibilityLabel(), "Resume")
        XCTAssertNotNil(glyph(live).image, "no such symbol")

        live.queue(resumeData: Data([1]))
        XCTAssertEqual(glyph(live).accessibilityLabel(), "Pause")

        live.fail(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), resumeData: nil)
        XCTAssertEqual(glyph(live).accessibilityLabel(), "Retry")
    }

    /// Pause sits where Show in Finder and Retry sit, so the column does not
    /// move as a row changes state, and the longest status line stops short
    /// of it rather than running under it.
    func testThePauseGlyphHoldsTheSameColumn() throws {
        let request = URLRequest(url: URL(string: "https://example.com/big.bin")!)
        let width = Tokens.Metric.downloadsPanel.width
        func laidOut(_ item: DownloadItem) -> DownloadsPanelRowView {
            let row = DownloadsPanelRowView(item: item)
            row.frame = NSRect(x: 0, y: 0, width: width, height: 80)
            row.layoutSubtreeIfNeeded()
            row.frame.size.height = row.fittingSize.height
            row.layoutSubtreeIfNeeded()
            return row
        }
        func glyphFrame(_ row: DownloadsPanelRowView) -> NSRect {
            row.convert(row.trailingGlyph.bounds, from: row.trailingGlyph)
        }

        let live = DownloadItem(request: request, pageURL: nil, filename: String(repeating: "statement-", count: 8) + ".pdf", spaceID: nil)
        let progress = Progress(totalUnitCount: 240_000_000)
        progress.completedUnitCount = 18_400_000
        live.willWrite(to: URL(filePath: "/tmp/big.bin"), progress: progress)
        let liveRow = laidOut(live)
        let failed = DownloadItem(request: request, pageURL: nil, filename: "big.bin", spaceID: nil)
        failed.fail(.network, resumeData: nil)
        let failedRow = laidOut(failed)

        XCTAssertEqual(glyphFrame(liveRow), glyphFrame(failedRow), "the glyph moved between states")
        XCTAssertEqual(glyphFrame(liveRow).width, Tokens.Metric.rowTrailingChip.width)
        let texts = liveRow.subviews.flatMap(\.subviews).flatMap(\.subviews).compactMap { $0 as? NSTextField }
        XCTAssertEqual(texts.count, 2)
        for text in texts {
            let frame = liveRow.convert(text.bounds, from: text)
            XCTAssertLessThanOrEqual(frame.maxX, glyphFrame(liveRow).minX, "\(text.stringValue) runs under the glyph")
        }
        XCTAssertTrue(texts.contains { $0.stringValue.hasSuffix("restarts if paused") })
    }
}

/// A finished row hands its file to a drag the way Finder would: a file URL
/// on the pasteboard. A row with nothing on disk has nothing to hand over.
@MainActor
final class DownloadsDragTests: XCTestCase {

    private var folder: URL!
    private var autoOpen: Any?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "luna-drag-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // `finish()` opens a safe file when this is on; a test must not.
        autoOpen = UserDefaults.standard.object(forKey: DownloadDestination.autoOpenKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.autoOpenKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(autoOpen, forKey: DownloadDestination.autoOpenKey)
        try? FileManager.default.removeItem(at: folder)
    }

    private func finished(_ name: String) throws -> (DownloadItem, URL) {
        let file = folder.appending(path: name)
        try Data("moon".utf8).write(to: file)
        let item = DownloadItem(request: nil, pageURL: nil, filename: name, spaceID: nil)
        item.willWrite(to: file, progress: nil)
        item.finish()
        return (item, file)
    }

    func testAFinishedRowDragsItsFileAsAFileURL() throws {
        let (item, file) = try finished("statement.pdf")
        let row = DownloadsPanelRowView(item: item)
        let dragged = try XCTUnwrap(row.draggingItem(at: .zero), "a finished file on disk must drag")

        let pasteboard = NSPasteboard(name: .init("luna-drag-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        let writer = try XCTUnwrap(dragged.item as? NSPasteboardWriting)
        XCTAssertTrue(pasteboard.writeObjects([writer]))
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        XCTAssertEqual(urls?.map(\.standardizedFileURL), [file.standardizedFileURL])
    }

    func testARunningDownloadDoesNotDrag() {
        let item = DownloadItem(request: nil, pageURL: nil, filename: "big.zip", spaceID: nil)
        item.willWrite(to: folder.appending(path: "big.zip"), progress: nil)
        XCTAssertNil(DownloadsPanelRowView(item: item).draggingItem(at: .zero))
    }

    func testAFileGoneFromDiskDoesNotDrag() throws {
        let (item, file) = try finished("notes.txt")
        try FileManager.default.removeItem(at: file)
        XCTAssertNil(DownloadsPanelRowView(item: item).draggingItem(at: .zero))
    }
}
