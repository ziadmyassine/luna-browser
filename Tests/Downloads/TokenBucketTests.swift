//
//  TokenBucketTests.swift
//  LunaTests
//
//  The speed limit, on a simulated clock: a link far faster than the limit,
//  three slices drawing on one bucket and obeying every wait it hands back.
//

import XCTest
@testable import Luna

final class TokenBucketTests: XCTestCase {

    private static let megabyte = 1024.0 * 1024.0

    /// Bytes per second the three slices achieve together under `limit`.
    private func throughput(limit: Double, link: Double, total: Double, chunk: Int = 64 * 1024) -> Double {
        var bucket = TokenBucket(bytesPerSecond: limit, at: 0)
        // Each slice's own clock: when it may next deliver a chunk.
        var clocks = [0.0, 0.0, 0.0]
        var received = 0.0
        var slice = 0
        while received < total {
            let now = clocks[slice] + Double(chunk) / (link / 3)
            let wait = bucket.take(chunk, at: now)
            XCTAssertGreaterThanOrEqual(wait, 0)
            clocks[slice] = now + wait
            received += Double(chunk)
            slice = (slice + 1) % clocks.count
        }
        return received / (clocks.max() ?? 1)
    }

    func testThroughputStaysWithin10PercentOfTheLimit() {
        for limit in [1.0, 2.0, 5.0, 20.0] {
            let achieved = throughput(limit: limit * Self.megabyte, link: 100 * Self.megabyte, total: 60 * Self.megabyte)
            XCTAssertEqual(achieved / (limit * Self.megabyte), 1, accuracy: 0.1, "\(limit) MB/s came out at \(achieved / Self.megabyte)")
        }
    }

    func testALinkSlowerThanTheLimitIsNotHeldBack() {
        let achieved = throughput(limit: 50 * Self.megabyte, link: 10 * Self.megabyte, total: 30 * Self.megabyte)
        XCTAssertEqual(achieved / (10 * Self.megabyte), 1, accuracy: 0.05)
    }

    func testNoLimitNeverWaits() {
        var bucket = TokenBucket(bytesPerSecond: 0, at: 0)
        XCTAssertEqual(bucket.take(10_000_000, at: 0.001), 0)
    }
}
