//
//  TabSleepStatusTests.swift
//  LunaTests
//
//  The keep-awake menu's status and memory lines, and the hover card's, for
//  every state in the approved copy table: which state a tab is in, then the
//  words for it. Times are formatted in a fixed locale and time zone so the
//  expected strings do not depend on the Mac running the test.
//

import BrowserKit
import XCTest
@testable import Luna

final class TabSleepStatusTests: XCTestCase {

    private let id = UUID()
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
        return calendar
    }()
    private let british = Locale(identifier: "en_GB")
    /// 2026-12-19 14:40 in Copenhagen.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 14, minute: 40))!
    }

    // MARK: - Which state

    private func state(
        live: TabActivity?,
        active: Bool = false,
        keepAwake: KeepAwake? = nil,
        sleptForMemory: Bool = false,
        expectedSleep: Date? = nil,
        policy: HibernationPolicy = .relaxed
    ) -> TabSleepStatus.State {
        TabSleepStatus.state(
            .init(
                live: live, isActive: active, keepAwake: keepAwake, sleptForMemory: sleptForMemory,
                expectedSleep: expectedSleep, policy: policy
            ),
            now: now
        )
    }

    private func activity(
        audible: Bool = false, unsent: Bool = false, nowPlaying: Bool = false, keepAwake: KeepAwake? = nil
    ) -> TabActivity {
        TabActivity(
            id: id, lastActiveAt: now, isAudible: audible, hasUnsavedInput: unsent,
            holdsNowPlaying: nowPlaying, keepAwake: keepAwake
        )
    }

    func testTheTabInFrontSleepsAfterTheProfilesThreshold() {
        XCTAssertEqual(state(live: activity(), active: true), .inFront(idleThreshold: 30 * 60))
        XCTAssertEqual(state(live: activity(), active: true, policy: .tight), .inFront(idleThreshold: 5 * 60))
    }

    func testABackgroundTabCountsDownToItsExpectedSleep() {
        let sleep = now.addingTimeInterval(12 * 60)
        XCTAssertEqual(state(live: activity(), expectedSleep: sleep), .sleeps(at: sleep))
    }

    func testAColdTabIsAsleep() {
        XCTAssertEqual(state(live: nil), .asleep(forMemory: false))
    }

    /// Kept awake and put to sleep anyway: only critical pressure does that.
    /// A kept tab that is cold for any other reason (a relaunch, or kept while
    /// it was already asleep) is plainly asleep.
    func testAKeptTabPutToSleepForMemorySaysSo() {
        XCTAssertEqual(state(live: nil, keepAwake: .always, sleptForMemory: true), .asleep(forMemory: true))
        XCTAssertEqual(state(live: nil, keepAwake: .always), .asleep(forMemory: false))
        let lapsed = KeepAwake.until(now.addingTimeInterval(-60))
        XCTAssertEqual(state(live: nil, keepAwake: lapsed, sleptForMemory: true), .asleep(forMemory: false))
    }

    func testSoundAndUnsentTextKeepATabAwake() {
        XCTAssertEqual(state(live: activity(audible: true)), .playingSound)
        XCTAssertEqual(state(live: activity(unsent: true)), .unsentText)
    }

    /// The user's choice is what the line reports, over the rule that would
    /// have kept the tab anyway.
    func testKeptAwakeOutranksEverythingElse() {
        let end = now.addingTimeInterval(3600)
        XCTAssertEqual(state(live: activity(audible: true, keepAwake: .until(end)), active: true), .keptAwake(.until(end)))
        XCTAssertEqual(state(live: activity(keepAwake: .always)), .keptAwake(.always))
        let lapsed = activity(keepAwake: .until(now.addingTimeInterval(-1)))
        XCTAssertEqual(state(live: lapsed, expectedSleep: now), .sleeps(at: now))
    }

    func testTabsInsideTheBudgetAndHoldingNowPlaying() {
        XCTAssertEqual(state(live: activity()), .inBudget(8))
        XCTAssertEqual(state(live: activity(), policy: .tight), .inBudget(3))
        XCTAssertEqual(state(live: activity(nowPlaying: true)), .pausedMedia)
    }

    // MARK: - The status line

    private func line(_ state: TabSleepStatus.State, locale: Locale? = nil) -> String {
        TabSleepStatus.statusLine(state, now: now, calendar: calendar, locale: locale ?? british)
    }

    func testStatusLinesFromTheCopyTable() {
        XCTAssertEqual(line(.inFront(idleThreshold: 30 * 60)), "Sleeps 30 min after you leave it")
        XCTAssertEqual(line(.inFront(idleThreshold: 5 * 60)), "Sleeps 5 min after you leave it")
        XCTAssertEqual(line(.sleeps(at: now.addingTimeInterval(12 * 60))), "Sleeps in 12 min")
        XCTAssertEqual(line(.asleep(forMemory: false)), "Asleep")
        XCTAssertEqual(line(.playingSound), "Awake while it plays sound")
        XCTAssertEqual(line(.unsentText), "Awake while you have unsent text")
        XCTAssertEqual(line(.keptAwake(.always)), "Kept awake")
        XCTAssertEqual(line(.asleep(forMemory: true)), "Asleep because your Mac ran out of memory")
    }

    func testStatusLinesOutsideTheTable() {
        XCTAssertEqual(line(.inBudget(8)), "Awake while it's one of your last 8 tabs")
        XCTAssertEqual(line(.inBudget(3)), "Awake while it's one of your last 3 tabs")
        XCTAssertEqual(line(.pausedMedia), "Awake while its media is paused")
    }

    /// Minutes round up, so the line never says 0.
    func testMinutesRoundUp() {
        XCTAssertEqual(line(.sleeps(at: now.addingTimeInterval(11 * 60 + 1))), "Sleeps in 12 min")
        XCTAssertEqual(line(.sleeps(at: now.addingTimeInterval(30))), "Sleeps in 1 min")
        XCTAssertEqual(line(.sleeps(at: now)), "Sleeps in 1 min")
        XCTAssertEqual(line(.sleeps(at: now.addingTimeInterval(-45))), "Sleeps in 1 min", "the sweep runs late")
        XCTAssertEqual(line(.sleeps(at: now.addingTimeInterval(5 * 60))), "Sleeps in 5 min")
    }

    func testKeptUntilUsesTheClockFormat() {
        let end = now.addingTimeInterval(3600)
        XCTAssertEqual(line(.keptAwake(.until(end))), "Kept awake until 15:40")
        XCTAssertEqual(line(.keptAwake(.until(end)), locale: Locale(identifier: "en_US")), "Kept awake until 3:40\u{202F}PM")
    }

    func testKeptUntilPastMidnightSaysTomorrow() throws {
        let late = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 23, minute: 10)))
        let end = late.addingTimeInterval(10 * 3600)
        XCTAssertEqual(
            TabSleepStatus.statusLine(.keptAwake(.until(end)), now: late, calendar: calendar, locale: british),
            "Kept awake until tomorrow 09:10"
        )
    }

    // MARK: - Memory

    private let megabytes: UInt64 = 1_048_576

    func testMemoryLines() {
        XCTAssertEqual(TabSleepStatus.memoryLine(.sleeps(at: now), footprint: 640 * megabytes), "Uses 640 MB of memory")
        XCTAssertEqual(TabSleepStatus.memoryLine(.playingSound, footprint: 120 * megabytes), "Uses 120 MB of memory")
        XCTAssertEqual(TabSleepStatus.memoryLine(.asleep(forMemory: false), footprint: nil), "Reloads when you open it")
        XCTAssertEqual(TabSleepStatus.memoryLine(.asleep(forMemory: true), footprint: nil), "Reloads when you open it")
        XCTAssertNil(TabSleepStatus.memoryLine(.unsentText, footprint: nil), "no process to read yet")
    }

    func testTheCardShowsTheBareNumberAndNothingForASleepingTab() {
        XCTAssertEqual(TabSleepStatus.memoryNumber(.keptAwake(.always), footprint: 640 * megabytes), "640 MB")
        XCTAssertEqual(TabSleepStatus.memoryNumber(.sleeps(at: now), footprint: 90 * megabytes + 600_000), "91 MB")
        XCTAssertNil(TabSleepStatus.memoryNumber(.asleep(forMemory: false), footprint: 640 * megabytes))
        XCTAssertNil(TabSleepStatus.memoryNumber(.sleeps(at: now), footprint: nil))
    }
}
