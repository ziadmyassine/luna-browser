import Foundation
import Testing
@testable import BrowserKit

// The four things in §19.2 / §6.3 / §6.8 that break silently: a tab that should
// have stayed awake, a tab that never goes to sleep, a snapshot cache that eats
// the disk, and a pinned tab that archives itself overnight.

@Suite("Hibernation policy (§19.2)")
struct HibernationPolicyTests {

    private let now = Date()
    private let policy = HibernationPolicy(liveBudget: 4, idleThreshold: 300, pressureBudget: 2)

    /// ids[0] is active and most recently used; ids[5] is the coldest.
    private func scenario(
        count: Int = 6,
        idle: TimeInterval = 600,
        audible: Set<Int> = [],
        dirty: Set<Int> = []
    ) -> (ids: [UUID], live: [TabActivity]) {
        let ids = (0..<count).map { _ in UUID() }
        let live = ids.enumerated().map { index, id in
            TabActivity(
                id: id,
                lastActiveAt: now.addingTimeInterval(-idle),
                isAudible: audible.contains(index),
                hasUnsavedInput: dirty.contains(index)
            )
        }
        return (ids, live)
    }

    @Test("the active tab and the last three stay awake; the rest go")
    func keepsActivePlusThree() {
        let (ids, live) = scenario()
        let doomed = policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now)
        #expect(Set(doomed) == Set(ids[4...]))
    }

    /// The budget is not a countdown: a tab inside it never hibernates on age.
    @Test("a tab inside the budget is never hibernated for being idle")
    func budgetBeatsIdle() {
        let (ids, live) = scenario(count: 4, idle: 60 * 60 * 24)
        #expect(policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now).isEmpty)
    }

    @Test("a tab outside the budget survives until the idle threshold")
    func waitsOutTheIdleThreshold() {
        let (ids, live) = scenario(idle: 299)
        #expect(policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now).isEmpty)

        let (lateIDs, lateLive) = scenario(idle: 301)
        #expect(policy.tabsToHibernate(live: lateLive, mru: lateIDs, visible: [lateIDs[0]], now: now).count == 2)
    }

    @Test("audible tabs and tabs with unsaved input are exempt")
    func exemptions() {
        let (ids, live) = scenario(audible: [5], dirty: [4])
        #expect(policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now).isEmpty)
    }

    /// Critical pressure collapses the budget to the active tab — but never
    /// takes the music or a half-typed reply with it.
    @Test("critical memory pressure keeps only the active tab, audio and unsaved input")
    func memoryPressure() {
        let (ids, live) = scenario(audible: [5], dirty: [4])
        let doomed = policy.tabsToHibernate(
            live: live, mru: ids, visible: [ids[0]], now: now, pressure: .critical
        )
        #expect(Set(doomed) == Set(ids[1...3]))
    }

    /// A warning keeps the tabs one switch away, so the first request for
    /// memory does not make every tab switch a reload.
    @Test("a memory warning keeps the most recent tabs")
    func memoryWarning() {
        let (ids, live) = scenario(idle: 0)
        let doomed = policy.tabsToHibernate(
            live: live, mru: ids, visible: [ids[0]], now: now, pressure: .warning
        )
        #expect(Set(doomed) == Set(ids[2...]))
    }

    /// Pressure ignores the idle grace period; that is the whole point of it.
    @Test("memory pressure ignores the idle threshold")
    func memoryPressureIgnoresIdle() {
        let (ids, live) = scenario(idle: 0)
        let doomed = policy.tabsToHibernate(
            live: live, mru: ids, visible: [ids[0]], now: now, pressure: .critical
        )
        #expect(doomed.count == 5)
    }

    /// Every tab on screen stays, however cold and whatever the pressure: a window
    /// behind the front one, or a second split pane, is still being looked at.
    @Test("every visible tab survives critical memory pressure")
    func visibleTabsSurvivePressure() {
        let (ids, live) = scenario()
        let doomed = policy.tabsToHibernate(
            live: live, mru: [], visible: [ids[0], ids[5]], now: now, pressure: .critical
        )
        #expect(Set(doomed) == Set(ids[1...4]))
    }

    /// A popup adopted mid-session is live without ever reaching the MRU list.
    @Test("a live tab missing from the MRU list is still a candidate")
    func unknownTabIsHibernated() {
        let (ids, live) = scenario(count: 2)
        let doomed = policy.tabsToHibernate(live: live, mru: [ids[0]], visible: [ids[0]], now: now)
        #expect(doomed == [ids[1]])
    }

    // MARK: - Adaptive profiles

    @Test("the profiles are 8 tabs / 30 min while memory is free, 3 tabs / 5 min under pressure")
    func profiles() {
        #expect(HibernationPolicy.relaxed == HibernationPolicy(liveBudget: 8, idleThreshold: 30 * 60, pressureBudget: 3))
        #expect(HibernationPolicy.tight == HibernationPolicy(liveBudget: 3, idleThreshold: 5 * 60, pressureBudget: 3))
        #expect(HibernationPolicy.profile(after: .normal) == .relaxed)
        #expect(HibernationPolicy.profile(after: .warning) == .tight)
        #expect(HibernationPolicy.profile(after: .critical) == .tight)
    }

    /// The tab the brief names: fourth most recent, idle six minutes. A
    /// warning makes the next ordinary sweep take it; `.normal` gives it back.
    @Test("after a warning a tab idle 6 min outside MRU-3 sleeps; after .normal it is kept")
    func adaptiveSweep() {
        let (ids, live) = scenario(count: 4, idle: 6 * 60)
        let tight = HibernationPolicy.profile(after: .warning)
        #expect(tight.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now) == [ids[3]])
        let relaxed = HibernationPolicy.profile(after: .normal)
        #expect(relaxed.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now).isEmpty)
    }

    // MARK: - Keep awake

    @Test("a kept-awake tab survives the idle sweep and a warning, but not critical pressure")
    func keepAwakeExemption() {
        var (ids, live) = scenario()
        live[5].keepAwake = .always
        live[4].keepAwake = .until(now.addingTimeInterval(60))
        let normal = policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now)
        #expect(normal.isEmpty)
        let warning = policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now, pressure: .warning)
        #expect(Set(warning) == Set(ids[2...3]))
        let critical = policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now, pressure: .critical)
        #expect(Set(critical) == Set(ids[1...]))
    }

    @Test("a keep-awake that has run out is no exemption")
    func keepAwakeExpires() {
        var (ids, live) = scenario()
        live[5].keepAwake = .until(now.addingTimeInterval(-1))
        #expect(Set(policy.tabsToHibernate(live: live, mru: ids, visible: [ids[0]], now: now)) == Set(ids[4...]))
    }

    // MARK: - Expected sleep

    @Test("no sleep time for the active, audible, typed-into, kept-awake, now-playing or in-budget tab")
    func expectedSleepNil() {
        var (ids, live) = scenario(audible: [4], dirty: [5])
        func sleep(_ index: Int) -> Date? {
            policy.expectedSleep(of: live[index], mru: ids, visible: [ids[0]], now: now)
        }
        #expect(sleep(0) == nil, "active")
        #expect(sleep(2) == nil, "inside the budget")
        #expect(sleep(4) == nil, "audible")
        #expect(sleep(5) == nil, "unsaved input")
        live[4].isAudible = false
        live[4].keepAwake = .always
        #expect(sleep(4) == nil, "kept awake")
        live[4].keepAwake = nil
        live[4].holdsNowPlaying = true
        #expect(sleep(4) == nil, "now playing")
    }

    @Test("an idle tab outside the budget sleeps at the threshold, or at once if it is past it")
    func expectedSleepDate() {
        let (ids, live) = scenario(idle: 60)
        #expect(policy.expectedSleep(of: live[5], mru: ids, visible: [ids[0]], now: now) == now.addingTimeInterval(240))
        let (lateIDs, lateLive) = scenario(idle: 600)
        #expect(policy.expectedSleep(of: lateLive[5], mru: lateIDs, visible: [lateIDs[0]], now: now) == now)
    }

    @Test("a keep-awake with an end sleeps at whichever is later: the end or the threshold")
    func expectedSleepAfterKeepAwake() {
        var (ids, live) = scenario(idle: 60)
        live[5].keepAwake = .until(now.addingTimeInterval(3600))
        #expect(policy.expectedSleep(of: live[5], mru: ids, visible: [ids[0]], now: now) == now.addingTimeInterval(3600))
        live[5].keepAwake = .until(now.addingTimeInterval(10))
        #expect(policy.expectedSleep(of: live[5], mru: ids, visible: [ids[0]], now: now) == now.addingTimeInterval(240))
    }
}

@Suite("Auto-archive (§6.3)")
struct AutoArchiveTests {

    private let now = Date()
    private let space = UUID()

    private func tab(
        _ kind: TabKind,
        hoursIdle: Double,
        archivedAt: Date? = nil,
        url: String = "https://example.com"
    ) -> Tab {
        Tab(
            spaceID: space,
            kind: kind,
            url: URL(string: url)!,
            lastActiveAt: now.addingTimeInterval(-hoursIdle * 3600),
            archivedAt: archivedAt
        )
    }

    @Test("Today tabs idle past the threshold are archived")
    func archivesIdleTodayTabs() {
        let old = tab(.today, hoursIdle: 13)
        let fresh = tab(.today, hoursIdle: 11)
        #expect(AutoArchive.idleTabs([old, fresh], now: now, hours: 12) == [old.id])
    }

    /// The exemption that matters: a pinned tab archiving itself is the user's
    /// bookmark bar emptying overnight.
    @Test("pinned and Essentials are exempt however long they sit")
    func pinnedAndEssentialsAreExempt() {
        let tabs = [tab(.pinned, hoursIdle: 500), tab(.essential, hoursIdle: 500)]
        #expect(AutoArchive.idleTabs(tabs, now: now, hours: 12).isEmpty)
    }

    @Test("the active tab is exempt, and an archived tab is not archived twice")
    func activeAndAlreadyArchivedAreSkipped() {
        let active = tab(.today, hoursIdle: 99)
        let gone = tab(.today, hoursIdle: 99, archivedAt: now)
        #expect(AutoArchive.idleTabs([active, gone], now: now, hours: 12, excluding: [active.id]).isEmpty)
    }

    /// The shelf is itself `luna://history`, so without this exemption glancing
    /// at the archive and closing it files a row about the glance. `closeTab`
    /// reads the same predicate, which is why it is tested directly and not
    /// only through the sweep.
    @Test("Luna's own pages are never archived, by the sweep or by closing them")
    func internalPagesAreExempt() {
        let shelf = tab(.today, hoursIdle: 99, url: InternalPages.Page.history.url.absoluteString)
        let page = tab(.today, hoursIdle: 99)
        #expect(AutoArchive.idleTabs([shelf, page], now: now, hours: 12) == [page.id])
        #expect(!AutoArchive.isWorthArchiving(shelf))
        #expect(AutoArchive.isWorthArchiving(page))
    }

    /// §5.12: the same two exemptions hibernation keeps. Stopping the music or
    /// dropping a half-typed reply is as visible from the archive as from sleep.
    @Test("a tab playing audio or holding unsaved input is never archived")
    func audibleAndDirtyTabsAreExempt() {
        let playing = tab(.today, hoursIdle: 99)
        let typing = tab(.today, hoursIdle: 99)
        let idle = tab(.today, hoursIdle: 99)
        let activity = [
            TabActivity(id: playing.id, lastActiveAt: playing.lastActiveAt, isAudible: true),
            TabActivity(id: typing.id, lastActiveAt: typing.lastActiveAt, hasUnsavedInput: true),
            TabActivity(id: idle.id, lastActiveAt: idle.lastActiveAt)
        ]
        #expect(AutoArchive.idleTabs([playing, typing, idle], now: now, hours: 12, activity: activity) == [idle.id])
    }

    /// A tab the user asked to keep awake is one they mean to come back to,
    /// asleep or not; a keep-awake that has run out no longer says so.
    @Test("a tab kept awake is never archived")
    func keptAwakeTabsAreExempt() {
        var always = tab(.today, hoursIdle: 99)
        always.keepAwake = .always
        var timed = tab(.today, hoursIdle: 99)
        timed.keepAwake = .until(now.addingTimeInterval(60))
        var lapsed = tab(.today, hoursIdle: 99)
        lapsed.keepAwake = .until(now.addingTimeInterval(-60))
        #expect(AutoArchive.idleTabs([always, timed, lapsed], now: now, hours: 12) == [lapsed.id])
    }

    @Test("the choices run from 6 hours to 30 days, and never")
    func choicesIncludeWeekAndMonth() {
        #expect(AutoArchive.choices == [6, 12, 24, 7 * 24, 30 * 24, 0])
    }

    @Test("never (0 hours) archives nothing")
    func neverMeansNever() {
        #expect(AutoArchive.idleTabs([tab(.today, hoursIdle: 10_000)], now: now, hours: 0).isEmpty)
    }

    @Test("archived tabs expire after 30 days, not before")
    func retention() {
        let old = tab(.today, hoursIdle: 0, archivedAt: now.addingTimeInterval(-31 * 24 * 3600))
        let recent = tab(.today, hoursIdle: 0, archivedAt: now.addingTimeInterval(-29 * 24 * 3600))
        #expect(AutoArchive.expired([old, recent], now: now) == [old.id])
    }
}

@Suite("Snapshot LRU (§6.8)")
struct SnapshotStoreTests {

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "luna-snapshots-\(UUID().uuidString)")
    }

    @Test("the cache stays inside its budget and evicts least-recently-used first")
    func evictsLeastRecentlyUsed() async throws {
        let blob = Data(repeating: 0xAB, count: 1000)
        // Room for three blobs, not four.
        let store = SnapshotStore(directory: directory(), budget: 3500)
        let ids = (0..<4).map { _ in UUID() }
        for id in ids {
            await store.store(blob, for: id)
            // The LRU stamp is a `Date`; two writes in the same instant are not
            // ordered, so the test states the order it is asserting.
            try await Task.sleep(for: .milliseconds(10))
        }
        // Touching the oldest survivor makes it the newest.
        _ = await store.snapshot(for: ids[1])
        try await Task.sleep(for: .milliseconds(10))
        await store.store(blob, for: UUID())

        #expect(await store.usage <= 3500)
        #expect(await store.snapshot(for: ids[0]) == nil, "the first blob should have gone first")
        #expect(await store.snapshot(for: ids[1]) != nil, "a blob that was read is not the coldest")
    }

    @Test("a removed file does not stay in the index")
    func forgetsMissingFiles() async {
        let store = SnapshotStore(directory: directory())
        let id = UUID()
        await store.store(Data(repeating: 1, count: 10), for: id)
        await store.remove(id)
        #expect(await store.snapshot(for: id) == nil)
        #expect(await store.count == 0)
    }
}
