//
//  DownloadBenchTests.swift
//  LunaTests
//
//  The measurement `SegmentGate`'s setting waits on: real public files, five
//  alternating runs each, WebKit's one connection against three slices, every
//  file checked by SHA-256. Skipped unless `LUNA_BENCH=1`, because it moves
//  about 10 GB. Results go to docs/research/DOWNLOADS.md by hand.
//
//      TEST_RUNNER_LUNA_BENCH=1 xcodebuild -scheme Luna -derivedDataPath DerivedData \
//          test -only-testing:LunaTests/DownloadBenchTests
//

import BrowserKit
import CryptoKit
import WebKit
import XCTest
@testable import Luna

@MainActor
final class DownloadBenchTests: XCTestCase {

    /// Picked for `Accept-Ranges: bytes`, a strong validator and 100–310 MB,
    /// checked with `curl -I` on the day of the run.
    private static let files = [
        "https://fra-de-ping.vultr.com/vultr.com.100MB.bin",
        "https://cachefly.cachefly.net/100mb.test",
        "https://download-installer.cdn.mozilla.net/pub/firefox/releases/133.0/mac/en-US/Firefox%20133.0.dmg",
        "https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg",
        "https://download.blender.org/release/Blender4.2/blender-4.2.3-macos-arm64.dmg"
    ]
    private static let runs = 5

    private let directory = URL.temporaryDirectory.appending(path: "luna-bench-\(UUID().uuidString)")
    private var session: BrowserSession?

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LUNA_BENCH"] == "1", "set LUNA_BENCH=1 to run")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        UserDefaults.standard.set(directory.path(percentEncoded: false), forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.set(false, forKey: DownloadDestination.askKey)
        let store = try BrowserStore(path: directory.appending(path: "bench.sqlite"))
        session = try await BrowserSession.restored(store: store)
    }

    override func tearDown() async throws {
        session?.tearDown()
        session = nil
        UserDefaults.standard.removeObject(forKey: DownloadDestination.directoryKey)
        UserDefaults.standard.removeObject(forKey: SegmentGate.enabledKey)
        try? FileManager.default.removeItem(at: directory)
    }

    private struct Run {
        let seconds: Double
        let bytes: Int64
        let sha: String
        var megabytesPerSecond: Double { Double(bytes) / seconds / 1_048_576 }
    }

    func testSingleAgainstSegmented() async throws {
        var lines = [
            "| File | Size | Single median | Single p90 | Segmented median | Segmented p90 | Ratio |",
            "|---|---|---|---|---|---|---|"
        ]
        for file in Self.files {
            let url = try XCTUnwrap(URL(string: file))
            var single: [Run] = []
            var segmented: [Run] = []
            for run in 0 ..< Self.runs {
                // Alternating, so neither mode always meets a warm cache.
                for slices in run.isMultiple(of: 2) ? [false, true] : [true, false] {
                    let result = try await download(url, segmented: slices)
                    if slices { segmented.append(result) } else { single.append(result) }
                    let mode = slices ? "segmented" : "single"
                    print("BENCH| \(url.lastPathComponent) \(mode) \(format(result.megabytesPerSecond)) \(result.sha.prefix(12))")
                }
            }
            let hashes = Set((single + segmented).map(\.sha))
            XCTAssertEqual(hashes.count, 1, "\(url.lastPathComponent) came out different between runs")
            let size = single.first.map { String(format: "%.0f MB", Double($0.bytes) / 1_048_576) } ?? "?"
            let ratio = median(segmented) / median(single)
            lines.append("| \(url.host() ?? "") `\(url.lastPathComponent.removingPercentEncoding ?? "")` | \(size) | "
                + "\(format(median(single))) | \(format(p90(single))) | \(format(median(segmented))) | \(format(p90(segmented))) | "
                + String(format: "%.2f×", ratio) + " |")
        }
        print(lines.map { "BENCH-TABLE|" + $0 }.joined(separator: "\n"))
    }

    // MARK: - One download

    private func download(_ url: URL, segmented: Bool) async throws -> Run {
        let session = try XCTUnwrap(session)
        UserDefaults.standard.set(segmented, forKey: SegmentGate.enabledKey)
        let manager = DownloadManager()
        // Three of the five are disk images, which would stop at the risky-file
        // alert; standing in for it keeps the run unattended and off screen.
        manager.agentApproval = { _, _, _ in true }
        // Judged on this file alone, not on the run before it.
        manager.lastBytesPerSecond = nil
        let spaceID = session.activeSpaceID
        let webView = WebViewFactory.makeWebView(dataStore: session.dataStore(forSpace: spaceID))
        let started = Date()
        let download = await webView.startDownload(using: URLRequest(url: url))
        let item = manager.begin(download, inSpace: spaceID, session: session)
        var wentSegmented = false
        let deadline = Date().addingTimeInterval(300)
        while item.state == .inProgress, Date() < deadline {
            wentSegmented = wentSegmented || manager.segments[item.id] != nil
            try await Task.sleep(for: .milliseconds(10))
        }
        let seconds = Date().timeIntervalSince(started)
        XCTAssertEqual(item.state, .finished, "\(url.lastPathComponent) did not finish")
        XCTAssertEqual(wentSegmented, segmented, "\(url.lastPathComponent) took the wrong path")
        let file = try XCTUnwrap(item.destination)
        defer { try? FileManager.default.removeItem(at: file) }
        let (bytes, sha) = try digest(file)
        _ = webView
        return Run(seconds: seconds, bytes: bytes, sha: sha)
    }

    private func digest(_ url: URL) throws -> (Int64, String) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var count: Int64 = 0
        while let chunk = try handle.read(upToCount: 8 * 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
            count += Int64(chunk.count)
        }
        return (count, hasher.finalize().map { String(format: "%02x", $0) }.joined())
    }

    // MARK: - Statistics

    private func median(_ runs: [Run]) -> Double {
        let rates = runs.map(\.megabytesPerSecond).sorted()
        guard !rates.isEmpty else { return 0 }
        let middle = rates.count / 2
        return rates.count.isMultiple(of: 2) ? (rates[middle - 1] + rates[middle]) / 2 : rates[middle]
    }

    /// The rate at the 90th-percentile time, nearest rank: the slow tail.
    private func p90(_ runs: [Run]) -> Double {
        let times = runs.map(\.seconds).sorted()
        guard let bytes = runs.first?.bytes, !times.isEmpty else { return 0 }
        let rank = min(times.count - 1, Int((0.9 * Double(times.count)).rounded(.up)) - 1)
        return Double(bytes) / times[rank] / 1_048_576
    }

    private func format(_ rate: Double) -> String {
        String(format: "%.1f MB/s", rate)
    }
}
