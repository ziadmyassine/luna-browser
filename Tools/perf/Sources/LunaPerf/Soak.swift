//
//  Soak.swift
//  luna-perf
//
//  What `soak` makes of its samples: a growth rate per process, and the
//  processes growing faster than the limit. Apart from the scenario so the
//  arithmetic is tested without a browser.
//

import Foundation

/// One process's footprint at one moment of the run.
struct SoakSample: Sendable {
    var seconds: Double
    var pid: Int32
    /// What the process is to the browser: the harness, a tab, an extension
    /// host, Networking or GPU.
    var role: String
    var megabytes: Double
}

/// One process over the run.
struct SoakTrend: Sendable {
    var pid: Int32
    var role: String
    var first: Double
    var last: Double
    var peak: Double
    /// The least-squares slope through every sample, so one late subresource
    /// or one collection does not decide the verdict the way first-to-last would.
    var megabytesPerMinute: Double
    var samples: Int
}

enum Soak {

    /// A process growing faster than this for the length of a run is a leak
    /// or a page that will be one: the leaking extension host measured 35–57
    /// MB/min, every page and every other extension 0 (docs/PERF.md, Soak).
    static let limitMegabytesPerMinute = 20.0

    /// Per pid, in the order each first appeared. A process WebKit replaced is
    /// two pids and two trends, never one line drawn through the cliff.
    static func trends(_ samples: [SoakSample]) -> [SoakTrend] {
        var order: [Int32] = []
        var byPid: [Int32: [SoakSample]] = [:]
        for sample in samples {
            if byPid[sample.pid] == nil { order.append(sample.pid) }
            byPid[sample.pid, default: []].append(sample)
        }
        return order.compactMap { pid in
            guard let points = byPid[pid]?.sorted(by: { $0.seconds < $1.seconds }),
                  let first = points.first, let last = points.last
            else { return nil }
            return SoakTrend(
                pid: pid,
                role: last.role,
                first: first.megabytes,
                last: last.megabytes,
                peak: points.map(\.megabytes).max() ?? 0,
                megabytesPerMinute: slope(points),
                samples: points.count
            )
        }
    }

    /// The trends over `limit`. Two samples are a line through anything, so a
    /// process needs three before it is judged.
    static func offenders(_ trends: [SoakTrend], limit: Double = limitMegabytesPerMinute) -> [SoakTrend] {
        trends.filter { $0.samples >= 3 && $0.megabytesPerMinute > limit }
    }

    /// The run as a Markdown table, grouped by role, for the report and docs/PERF.md.
    /// Processes too short-lived to judge fold into one row per role: an
    /// extension background reloaded every minute is one finding, not twenty rows.
    static func table(_ trends: [SoakTrend], limit: Double = limitMegabytesPerMinute) -> String {
        var lines = [
            "| Role | pid | Start | End | Peak | MB/min | |",
            "|---|---|---|---|---|---|---|"
        ]
        let flagged = Set(offenders(trends, limit: limit).map(\.pid))
        let judged = trends.filter { $0.samples >= 3 }
        let brief = Dictionary(grouping: trends.filter { $0.samples < 3 }, by: \.role)
        for role in Set(judged.map(\.role)).union(brief.keys).sorted() {
            for trend in judged.filter({ $0.role == role }).sorted(by: { $0.pid < $1.pid }) {
                lines.append(String(
                    format: "| %@ | %d | %.0f MB | %.0f MB | %.0f MB | %+.1f | %@ |",
                    role as NSString, trend.pid, trend.first, trend.last, trend.peak, trend.megabytesPerMinute,
                    (flagged.contains(trend.pid) ? "**over**" : "") as NSString
                ))
            }
            guard let group = brief[role] else { continue }
            let sizes = group.flatMap { [$0.first, $0.last] }
            lines.append(String(
                format: "| %@ | %@ | %.0f–%.0f MB | | | | |",
                role as NSString,
                (group.count == 1 ? "1 process, too short to judge" : "\(group.count) processes, each too short to judge") as NSString,
                sizes.min() ?? 0, sizes.max() ?? 0
            ))
        }
        return lines.joined(separator: "\n")
    }

    private static func slope(_ points: [SoakSample]) -> Double {
        guard points.count >= 2 else { return 0 }
        let minutes = points.map { $0.seconds / 60 }
        let meanX = minutes.reduce(0, +) / Double(points.count)
        let meanY = points.map(\.megabytes).reduce(0, +) / Double(points.count)
        var sxy = 0.0
        var sxx = 0.0
        for (x, point) in zip(minutes, points) {
            sxy += (x - meanX) * (point.megabytes - meanY)
            sxx += (x - meanX) * (x - meanX)
        }
        return sxx > 0 ? sxy / sxx : 0
    }
}
