//
//  BrowserSession+KeepAwake.swift
//  Luna
//
//  Keep Awake, as the tab menu, the View menu and the Command Bar offer it: a
//  submenu that says when the tab sleeps and what it uses, then For 1 Hour,
//  For 4 Hours, Always and Stop Keeping Awake. The rule itself is §19.2's
//  (`HibernationPolicy`); this is the words and the choice.
//
//  A choice never wakes a tab that is asleep. It is stored on the row and
//  applies from the next time the tab is opened.
//

import AppKit
import BrowserKit

/// The three lengths the submenu offers.
enum KeepAwakeChoice: CaseIterable, Sendable {
    case oneHour, fourHours, always

    var title: String {
        switch self {
        case .oneHour: String(localized: "For 1 Hour")
        case .fourHours: String(localized: "For 4 Hours")
        case .always: String(localized: "Always")
        }
    }

    func keepAwake(from now: Date) -> KeepAwake {
        switch self {
        case .oneHour: .until(now.addingTimeInterval(60 * 60))
        case .fourHours: .until(now.addingTimeInterval(4 * 60 * 60))
        case .always: .always
        }
    }
}

extension BrowserSession {

    /// Which length each tab was given, for the checkmark. The row stores only
    /// the end, and an end three hours away is For 4 Hours chosen an hour ago
    /// as much as anything. Not persisted: after a relaunch the end is read
    /// as the nearer of the two.
    private static var keepAwakeChoices: [UUID: KeepAwakeChoice] = [:]

    func keepAwake(_ choice: KeepAwakeChoice?, tab id: UUID, now: Date = Date()) {
        Self.keepAwakeChoices[id] = choice
        setKeepAwake(choice?.keepAwake(from: now), tab: id)
    }

    /// The length that is ticked, or nil for a tab not kept awake.
    func keepAwakeChoice(of id: UUID, now: Date = Date()) -> KeepAwakeChoice? {
        guard let kept = tab(id)?.keepAwake, kept.holds(at: now) else { return nil }
        switch kept {
        case .always: return .always
        case let .until(end):
            if let chosen = Self.keepAwakeChoices[id], chosen != .always { return chosen }
            return end.timeIntervalSince(now) > 60 * 60 ? .fourHours : .oneHour
        }
    }

    /// Tabs that draw the cup: kept awake and awake. A sleeping tab draws no
    /// mark, because after a relaunch nearly every tab is asleep and the cup
    /// would be on most rows.
    var keptAwakeTabIDs: Set<UUID> {
        Set(controllers.keys.filter(showsKeptAwakeMark))
    }

    func showsKeptAwakeMark(_ id: UUID) -> Bool {
        controllers[id]?.webView != nil && tab(id)?.keepAwake?.holds(at: Date()) == true
    }

    /// The tab's state, as `TabSleepStatus` words it.
    func sleepState(of id: UUID, now: Date = Date()) -> TabSleepStatus.State? {
        guard let tab = tab(id) else { return nil }
        let facts = TabSleepStatus.Facts(
            live: TabLifecycle.liveActivity(in: self).first { $0.id == id },
            isActive: activeTabID == id,
            keepAwake: tab.keepAwake,
            sleptForMemory: TabLifecycle.sleptForMemory(id, in: self),
            expectedSleep: TabLifecycle.expectedSleep(of: id, in: self, now: now),
            policy: TabLifecycle.policy(in: self)
        )
        return TabSleepStatus.state(facts, now: now)
    }

    /// What the tab's page uses: its WebContent process's footprint. Two tabs
    /// sharing a process each show the process's number; nothing here adds
    /// them up.
    func memoryFootprint(of id: UUID) -> UInt64? {
        controllers[id]?.webContentPID.flatMap(ProcessFootprint.of(pid:))
    }

    /// The submenu, as it stands when it opens. Nil for a tab that is gone.
    func keepAwakeMenu(forTab id: UUID, now: Date = Date()) -> NSMenu? {
        guard let state = sleepState(of: id, now: now) else { return nil }
        return TabMenu.keepAwakeMenu(
            status: TabSleepStatus.statusLine(state, now: now),
            memory: TabSleepStatus.memoryLine(state, footprint: memoryFootprint(of: id)),
            current: keepAwakeChoice(of: id, now: now)
        ) { [weak self] choice in self?.keepAwake(choice, tab: id) }
    }

    /// The hover card's lines, read when it is put up or moved.
    func hoverCardSummary(forTab id: UUID, now: Date = Date()) -> TabHoverCard.Summary? {
        guard let tab = tab(id), let state = sleepState(of: id, now: now) else { return nil }
        let url = controllers[id]?.state.url ?? tab.url
        return TabHoverCard.Summary(
            host: URLPillView.domain(of: url),
            status: TabSleepStatus.statusLine(state, now: now),
            memory: TabSleepStatus.memoryNumber(state, footprint: memoryFootprint(of: id)),
            isKeptAwake: state.isKeptAwake
        )
    }
}
