//
//  TabSleepStatus.swift
//  Luna
//
//  When a tab goes to sleep and what it costs awake, in words: the Keep Awake
//  submenu's header and memory line, and the hover card's status line and
//  number. Pure, so every state in the copy table is a test case
//  (`TabSleepStatusTests`). Computed when the menu or the card opens; nothing
//  here ticks.
//

import BrowserKit
import Foundation

enum TabSleepStatus {

    /// What is keeping a tab awake, or when it goes. Earlier cases win:
    /// `state(_:now:)` is that order written down.
    enum State: Equatable {
        /// The user's choice, reported over any rule that would keep it anyway.
        case keptAwake(KeepAwake)
        case playingSound
        case unsentText
        /// The selected tab: its clock starts when it is left.
        case inFront(idleThreshold: TimeInterval)
        case sleeps(at: Date)
        /// Holding Now Playing with its media paused.
        case pausedMedia
        /// One of the most recent `liveBudget` tabs, which the sweep keeps.
        case inBudget(Int)
        /// No web view. `forMemory` only for a kept tab critical pressure took.
        case asleep(forMemory: Bool)

        var isKeptAwake: Bool {
            if case .keptAwake = self { return true }
            return false
        }
    }

    /// What the state is read from, as the session knows it.
    struct Facts {
        /// The tab as the sweep sees it, nil for a tab with no web view.
        var live: TabActivity?
        var isActive = false
        var keepAwake: KeepAwake?
        /// The sweep put it to sleep under critical pressure while it was kept
        /// awake (`TabLifecycle.sleptForMemory`).
        var sleptForMemory = false
        /// `TabLifecycle.expectedSleep(of:in:)`.
        var expectedSleep: Date?
        /// The profile the sweep is running now, so under pressure every
        /// number is the tight one.
        var policy = HibernationPolicy.relaxed
    }

    static func state(_ facts: Facts, now: Date) -> State {
        guard let live = facts.live else {
            return .asleep(forMemory: facts.sleptForMemory && facts.keepAwake?.holds(at: now) == true)
        }
        if let kept = live.keepAwake, kept.holds(at: now) { return .keptAwake(kept) }
        if live.isAudible { return .playingSound }
        if live.hasUnsavedInput { return .unsentText }
        if facts.isActive { return .inFront(idleThreshold: facts.policy.idleThreshold) }
        if let expectedSleep = facts.expectedSleep { return .sleeps(at: expectedSleep) }
        if live.holdsNowPlaying { return .pausedMedia }
        return .inBudget(facts.policy.liveBudget)
    }

    /// The submenu's header and the card's status line.
    ///
    /// Minutes round up, so a tab about to go never reads "0 min"; the sweep
    /// can run up to 90 s after the date, and a date already passed still
    /// reads 1. Times are the Mac's own clock format.
    static func statusLine(
        _ state: State,
        now: Date,
        calendar: Calendar = .autoupdatingCurrent,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        switch state {
        case let .keptAwake(kept):
            guard case let .until(end) = kept else { return String(localized: "Kept awake") }
            return keptUntil(end, now: now, calendar: calendar, locale: locale)
        case .playingSound:
            return String(localized: "Awake while it plays sound")
        case .unsentText:
            return String(localized: "Awake while you have unsent text")
        case let .inFront(threshold):
            let minutes = Int((threshold / 60).rounded(.up))
            return String(localized: "Sleeps \(minutes) min after you leave it")
        case let .sleeps(date):
            let minutes = max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
            return String(localized: "Sleeps in \(minutes) min")
        case .pausedMedia:
            return String(localized: "Awake while its media is paused")
        case let .inBudget(budget):
            return String(localized: "Awake while it's one of your last \(budget) tabs")
        case let .asleep(forMemory):
            return forMemory ? String(localized: "Asleep because your Mac ran out of memory") : String(localized: "Asleep")
        }
    }

    /// The submenu's disabled second line. Nil for an awake tab whose process
    /// cannot be read yet: no line beats a wrong one.
    static func memoryLine(_ state: State, footprint: UInt64?) -> String? {
        if case .asleep = state { return String(localized: "Reloads when you open it") }
        return footprint.map { String(localized: "Uses \(megabytes($0)) MB of memory") }
    }

    /// The card's bare number. None for a tab that is asleep.
    static func memoryNumber(_ state: State, footprint: UInt64?) -> String? {
        if case .asleep = state { return nil }
        return footprint.map { String(localized: "\(megabytes($0)) MB") }
    }

    /// Rounded to the nearest megabyte, as the memory log rounds it
    /// (`MemoryTelemetry.line`).
    private static func megabytes(_ bytes: UInt64) -> UInt64 {
        (bytes + 524_288) / 1_048_576
    }

    private static func keptUntil(_ end: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        if calendar.isDate(end, inSameDayAs: now) {
            return String(localized: "Kept awake until \(formatter.string(from: end))")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(end, inSameDayAs: tomorrow) {
            return String(localized: "Kept awake until tomorrow \(formatter.string(from: end))")
        }
        formatter.dateStyle = .medium
        return String(localized: "Kept awake until \(formatter.string(from: end))")
    }
}
