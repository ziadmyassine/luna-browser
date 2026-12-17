//
//  TokenBucket.swift
//  Luna
//
//  The speed limit. URLSession has no rate cap of its own, so each slice
//  takes what it received from the bucket and is suspended for as long as
//  the bucket says. It runs into debt rather than refusing: the bytes have
//  already arrived, and the wait is what pays them back.
//

import Foundation

struct TokenBucket {

    /// 0 is no limit.
    private(set) var bytesPerSecond: Double
    private var tokens: Double
    private var last: TimeInterval
    /// Every byte taken since the rate was set.
    private(set) var taken: Double = 0

    /// Bytes taken and not yet paid for with a wait. A download ends owing
    /// this: its last chunks arrived, and nothing is left to hold back.
    var debt: Double { max(0, -tokens) }

    /// An eighth of a second's worth: enough to let a slice keep a steady
    /// stream, little enough that a short download still sees the limit.
    var burst: Double { bytesPerSecond / 8 }

    init(bytesPerSecond: Double, at now: TimeInterval) {
        self.bytesPerSecond = max(0, bytesPerSecond)
        tokens = 0
        last = now
        tokens = burst
    }

    /// Takes `bytes` and answers how long to wait before taking more.
    mutating func take(_ bytes: Int, at now: TimeInterval) -> TimeInterval {
        guard bytesPerSecond > 0 else { return 0 }
        tokens = min(burst, tokens + max(0, now - last) * bytesPerSecond)
        last = max(last, now)
        tokens -= Double(bytes)
        taken += Double(bytes)
        return tokens < 0 ? -tokens / bytesPerSecond : 0
    }

    mutating func setRate(_ bytesPerSecond: Double, at now: TimeInterval) {
        guard bytesPerSecond != self.bytesPerSecond else { return }
        self = TokenBucket(bytesPerSecond: bytesPerSecond, at: now)
    }
}
