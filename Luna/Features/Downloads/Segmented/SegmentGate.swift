//
//  SegmentGate.swift
//  Luna
//
//  Which downloads may leave WebKit to be fetched as three `Range` requests,
//  and how the file is cut. Pure, so every gate is tested on its own.
//
//  The gates are Chromium's (`parallel_download_utils.cc`): byte ranges, a
//  strong validator, a file worth cutting and time enough left for the extra
//  connections to pay off. Everything the fetch would lose by leaving WebKit
//  is why the rest are here (D17): a POST body, a private window's jar, and a
//  body the server encodes, whose ranges count bytes URLSession never hands
//  back.
//

import Foundation

enum SegmentGate {

    /// Settings' opt-in. Off unless the user turns it on.
    static let enabledKey = "downloads.segmented"
    /// Bytes per second across every segmented download; 0 is no limit.
    static let speedLimitKey = "downloads.speedLimit"

    /// Chromium's three.
    static let requests = 3
    static let minimumLength: Int64 = 5 * 1024 * 1024
    static let minimumSlice: Int64 = 1024 * 1024
    static let minimumSecondsLeft = 2.0

    struct Candidate {
        var isEnabled: Bool
        var method: String?
        var isPrivate: Bool
        /// The response WebKit asked a destination for: after redirects, so
        /// its URL is where the slices go.
        var response: URLResponse?
        /// The last download's measured rate; nil before there is one.
        var bytesPerSecond: Double?
    }

    static func allows(_ candidate: Candidate) -> Bool {
        guard candidate.isEnabled,
              !candidate.isPrivate,
              (candidate.method ?? "GET").uppercased() == "GET",
              let response = candidate.response as? HTTPURLResponse,
              response.statusCode == 200,
              let scheme = response.url?.scheme?.lowercased(), scheme == "http" || scheme == "https",
              response.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes",
              ResumePolicy.decide(response: response) == .resume,
              (response.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity",
              response.expectedContentLength >= minimumLength
        else { return false }
        guard let rate = candidate.bytesPerSecond, rate > 0 else { return true }
        return Double(response.expectedContentLength) / rate > minimumSecondsLeft
    }

    /// `length` in up to `requests` contiguous slices, none under
    /// `minimumSlice` unless the whole file is.
    static func slices(length: Int64) -> [Range<Int64>] {
        let count = max(1, min(Int64(requests), length / minimumSlice))
        let size = length / count
        return (0 ..< count).map { index in
            let start = index * size
            return start ..< (index == count - 1 ? length : start + size)
        }
    }
}
