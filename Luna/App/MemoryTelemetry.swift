//
//  MemoryTelemetry.swift
//  Luna
//
//  One line in the unified log saying where Luna's memory is: its own
//  process, each live tab's WebContent process, and each extension
//  background's. Every five minutes, and
//  whenever macOS reports memory pressure. Read it with
//  `log show --predicate 'subsystem == "dev.novapps.luna" AND category == "memory"'`.
//  It stays on this Mac.
//

import BrowserKit
import Foundation
import os

/// What `MemoryTelemetry.snapshot(session:)` measured. Sizes are bytes,
/// nil where the kernel would not say.
struct MemoryReport: Equatable {

    struct TabEntry: Equatable {
        let pid: pid_t
        let host: String?
        let footprint: UInt64?
    }

    /// A process running extension backgrounds. Extension ids are not
    /// browsing history, so they are logged in every build.
    struct ExtensionEntry: Equatable {
        let pid: pid_t
        let extensionIDs: [String]
        let footprint: UInt64?
    }

    let luna: UInt64?
    let tabs: [TabEntry]
    var extensions: [ExtensionEntry] = []

    /// Each process once: tabs that share one (a pop-up and its opener)
    /// would otherwise count it twice.
    var tabsTotal: UInt64 { distinctProcesses.values.reduce(0, +) }

    var processCount: Int { Set(tabs.map(\.pid)).count }

    private var distinctProcesses: [pid_t: UInt64] {
        var sizes: [pid_t: UInt64] = [:]
        for tab in tabs { sizes[tab.pid] = tab.footprint ?? sizes[tab.pid] ?? 0 }
        return sizes
    }
}

@MainActor
final class MemoryTelemetry {

    static let shared = MemoryTelemetry()

    static let interval: TimeInterval = 5 * 60
    /// The log has no deadline worth waking an idle Mac for (§19.6).
    static let tolerance: TimeInterval = 60

    /// Hosts are browsing history, and the unified log is kept for days and
    /// travels in a sysdiagnose. A release build logs pids and sizes only;
    /// Activity Monitor names the site of each WebContent pid.
    #if DEBUG
    static let logsHosts = true
    #else
    static let logsHosts = false
    #endif

    private let log = Logger(subsystem: "dev.novapps.luna", category: "memory")
    private weak var session: BrowserSession?
    private var timer: Timer?

    /// Begins the five-minute log for this session, replacing any earlier one.
    func start(session: BrowserSession) {
        self.session = session
        timer?.invalidate()
        // `[weak self]`: the timer retains its block.
        let timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.logNow(reason: "interval") }
        }
        timer.tolerance = Self.tolerance
        self.timer = timer
        logNow(reason: "start")
    }

    /// Logs one line now. The memory-pressure handler calls this with the
    /// pressure level, so the log shows the state that set it off.
    func logNow(reason: String) {
        guard let session else { return }
        let line = Self.line(for: Self.snapshot(session: session), showingHosts: Self.logsHosts)
        log.notice("\(reason, privacy: .public): \(line, privacy: .public)")
    }

    /// Luna's own footprint, and each tab with a WebContent process, largest first.
    static func snapshot(session: BrowserSession) -> MemoryReport {
        let tabs = session.controllers.values.compactMap { controller -> MemoryReport.TabEntry? in
            guard let pid = controller.webContentPID else { return nil }
            return .init(
                pid: pid,
                host: controller.state.url?.host(percentEncoded: false),
                footprint: ProcessFootprint.of(pid: pid)
            )
        }
        let sorted = tabs.sorted { ($0.footprint ?? 0, $1.pid) > ($1.footprint ?? 0, $0.pid) }
        let extensions = (session.extensions?.extensionProcesses() ?? []).map {
            MemoryReport.ExtensionEntry(pid: $0.pid, extensionIDs: $0.extensionIDs, footprint: ProcessFootprint.of(pid: $0.pid))
        }.sorted { ($0.footprint ?? 0, $1.pid) > ($1.footprint ?? 0, $0.pid) }
        return MemoryReport(luna: ProcessFootprint.current(), tabs: sorted, extensions: extensions)
    }

    /// `luna 173 MB, tabs 712 MB in 3 processes: 4512 mail.google.com 689 MB, …;
    /// extensions 1056 MB: 90532 nngceckb… 1056 MB, …`
    static func line(for report: MemoryReport, showingHosts: Bool = true) -> String {
        var line = "luna \(megabytes(report.luna)), tabs \(megabytes(report.tabsTotal)) in \(report.processCount) processes"
        if !report.tabs.isEmpty {
            line += ": " + report.tabs.map { tab in
                let host = showingHosts ? " \(tab.host ?? "-")" : ""
                return "\(tab.pid)\(host) \(megabytes(tab.footprint))"
            }.joined(separator: ", ")
        }
        guard !report.extensions.isEmpty else { return line }
        let total = report.extensions.compactMap(\.footprint).reduce(0, +)
        return line + "; extensions \(megabytes(total)): " + report.extensions.map {
            "\($0.pid) \($0.extensionIDs.joined(separator: "+")) \(megabytes($0.footprint))"
        }.joined(separator: ", ")
    }

    private static func megabytes(_ bytes: UInt64?) -> String {
        guard let bytes else { return "?" }
        return "\((bytes + 524_288) / 1_048_576) MB"
    }
}
