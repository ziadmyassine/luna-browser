//
//  SegmentGateTests.swift
//  LunaTests
//
//  Which downloads may be fetched in slices: one that passes every gate, and
//  each gate failing on its own. Then how a file is cut.
//

import XCTest
@testable import Luna

final class SegmentGateTests: XCTestCase {

    private static let megabyte: Int64 = 1024 * 1024

    private func response(
        url: String = "https://files.example/big.bin",
        _ headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        let base = [
            "Accept-Ranges": "bytes",
            "ETag": "\"v1\"",
            "Content-Length": "\(50 * Self.megabyte)"
        ]
        return HTTPURLResponse(
            url: URL(string: url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: base.merging(headers) { _, new in new }
        )!
    }

    private func candidate() -> SegmentGate.Candidate {
        SegmentGate.Candidate(
            isEnabled: true,
            method: "GET",
            isPrivate: false,
            response: response(),
            bytesPerSecond: nil
        )
    }

    func testAPlainLargeGETPasses() {
        XCTAssertTrue(SegmentGate.allows(candidate()))
    }

    func testSettingOffFails() {
        var input = candidate()
        input.isEnabled = false
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testPOSTFails() {
        var input = candidate()
        input.method = "POST"
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testNonHTTPSchemeFails() {
        var input = candidate()
        input.response = response(url: "ftp://files.example/big.bin")
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testPrivateFails() {
        var input = candidate()
        input.isPrivate = true
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testNoByteRangesFails() {
        var input = candidate()
        input.response = response(["Accept-Ranges": "none"])
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testWeakValidatorFails() {
        var input = candidate()
        input.response = response(["ETag": "W/\"v1\""])
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testUnderFiveMegabytesFails() {
        var input = candidate()
        input.response = response(["Content-Length": "\(5 * Self.megabyte - 1)"])
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testUnderTwoSecondsLeftFails() {
        var input = candidate()
        // 50 MB at 30 MB/s is under two seconds.
        input.bytesPerSecond = Double(30 * Self.megabyte)
        XCTAssertFalse(SegmentGate.allows(input))
        input.bytesPerSecond = Double(10 * Self.megabyte)
        XCTAssertTrue(SegmentGate.allows(input))
    }

    /// Ranges count encoded bytes and URLSession hands back decoded ones.
    func testEncodedBodyFails() {
        var input = candidate()
        input.response = response(["Content-Encoding": "gzip"])
        XCTAssertFalse(SegmentGate.allows(input))
    }

    func testThreeSlicesCoverTheFile() {
        let length = 50 * Self.megabyte + 7
        let slices = SegmentGate.slices(length: length)
        XCTAssertEqual(slices.count, 3)
        XCTAssertEqual(slices.first?.lowerBound, 0)
        XCTAssertEqual(slices.last?.upperBound, length)
        for (left, right) in zip(slices, slices.dropFirst()) {
            XCTAssertEqual(left.upperBound, right.lowerBound, "slices overlap or leave a gap")
        }
    }

    func testNoSliceIsUnderAMegabyte() {
        let slices = SegmentGate.slices(length: 2 * Self.megabyte + 10)
        XCTAssertEqual(slices.count, 2)
        XCTAssertTrue(slices.allSatisfy { $0.count >= Self.megabyte })
        XCTAssertEqual(SegmentGate.slices(length: Self.megabyte / 2), [0 ..< Self.megabyte / 2])
    }
}
