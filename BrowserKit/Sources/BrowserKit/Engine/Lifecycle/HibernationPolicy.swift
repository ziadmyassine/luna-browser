import Foundation

/// What the lifecycle pass knows about one live tab — the inputs §19.2's
/// policy is defined against, and nothing else. Keeping it a value type is what
/// lets the policy be tested without a window, a web view or a clock.
public struct TabActivity: Sendable, Equatable {
    public var id: UUID
    /// The last moment the tab was in front: when it was left, not when it
    /// was chosen. Measured from the choosing, an hour spent reading a tab
    /// counted as an hour of idleness the moment the user moved on.
    public var lastActiveAt: Date

    /// Whether any media element in any frame is audible: playing, unmuted,
    /// volume above zero. That is what `TabController`'s injected listener
    /// reports, and it is deliberately not what WebKit's own API reports —
    /// `requestMediaPlaybackState()` calls a muted autoplay video "playing",
    /// and `_isPlayingAudio` is SPI (D10). So a tab playing a silent video or a
    /// muted stream is not protected here and will hibernate; a tab playing
    /// a video with the sound on is (§18.4).
    public var isAudible: Bool

    /// The user has typed into a form control or a `contenteditable` since the
    /// document loaded. A heuristic, not a guarantee — see
    /// `BrowserSession+Lifecycle`'s script for exactly what it detects.
    public var hasUnsavedInput: Bool

    /// The tab whose media last played, paused or not (§18.4a). Its page is
    /// what the Mac's play/pause keys reach, and a page that has been put to
    /// sleep answers neither. Kept through a memory warning, not a critical one:
    /// a paused song is worth less than the processes the system would kill.
    public var holdsNowPlaying: Bool

    /// The user asked for this tab to stay awake (`Tab.keepAwake`).
    public var keepAwake: KeepAwake?

    /// Playing audio or holding unsaved input: closing the web view would stop
    /// the one or drop the other, and neither comes back from
    /// `interactionState`. Hibernation and auto-archive both keep these.
    public var mustStayOpen: Bool { isAudible || hasUnsavedInput }

    public init(
        id: UUID,
        lastActiveAt: Date,
        isAudible: Bool = false,
        hasUnsavedInput: Bool = false,
        holdsNowPlaying: Bool = false,
        keepAwake: KeepAwake? = nil
    ) {
        self.id = id
        self.lastActiveAt = lastActiveAt
        self.isAudible = isAudible
        self.hasUnsavedInput = hasUnsavedInput
        self.holdsNowPlaying = holdsNowPlaying
        self.keepAwake = keepAwake
    }
}

/// How hard macOS is asking for memory back, as the dispatch source reports it.
public enum MemoryPressure: Sendable, Equatable {
    case normal
    /// The system is short but managing: shed the tabs least likely to be
    /// wanted, keep the few most recent.
    case warning
    /// The next step is the system killing WebContent processes itself.
    case critical
}

/// §19.2's keep-alive rule, as a pure function.
///
/// Hibernating is cheap to get wrong in an invisible way: too eager and the
/// user loses a half-written comment, too lazy and the memory budget is a
/// slogan. So the decision lives here, where a test can state every case, and
/// the side effects — snapshot, tear down, persist — live in the session.
public struct HibernationPolicy: Sendable, Equatable {

    /// The visible tabs plus the last N used. `BrowserSession.liveTabBudget`
    /// passes 8. A sleeping tab reloads its page from scratch when it is
    /// chosen again, which is the wait Chromium browsers do not make anyone
    /// sit through. Six live tabs measured 808 MB of footprint (docs/PERF.md),
    /// so eight is about 1.1 GB, well inside §19.1's 3.5 GB.
    public var liveBudget: Int

    /// How long a tab outside the budget must sit untouched before it loses its
    /// web view. Memory pressure ignores it.
    public var idleThreshold: TimeInterval

    /// What a `.warning` keeps besides the visible tabs: the tabs one switch
    /// away, so the system's first request for memory does not turn every
    /// tab switch into a reload.
    public var pressureBudget: Int

    public init(liveBudget: Int = 8, idleThreshold: TimeInterval = 30 * 60, pressureBudget: Int = 3) {
        self.liveBudget = liveBudget
        self.idleThreshold = idleThreshold
        self.pressureBudget = pressureBudget
    }

    // MARK: - Profiles

    /// While memory is free: eight awake, each kept half an hour after it was
    /// left, so going back to a recent tab is a switch, not a reload.
    public static let relaxed = HibernationPolicy(liveBudget: 8, idleThreshold: 30 * 60, pressureBudget: 3)

    /// After macOS has asked for memory: the active tab and two more awake,
    /// the rest asleep five minutes after they were left. An awake tab
    /// measured 9 to 700 MB, so the gap between the profiles is up to 3.5 GB.
    public static let tight = HibernationPolicy(liveBudget: 3, idleThreshold: 5 * 60, pressureBudget: 3)

    /// Whether the last pressure event picks the profile. False keeps
    /// `relaxed` whatever the system says; the immediate pressure sweeps in
    /// `tabsToHibernate` apply either way.
    public static let adaptsToPressure = true

    /// The profile the ordinary sweep runs until the next pressure event:
    /// `tight` from a warning or a critical event until macOS reports `.normal`.
    public static func profile(after pressure: MemoryPressure) -> HibernationPolicy {
        adaptsToPressure && pressure != .normal ? .tight : .relaxed
    }

    /// Tabs that must keep their `WKWebView`.
    ///
    /// - Parameters:
    ///   - live: every tab that currently holds a web view.
    ///   - mru: tab ids, most recently used first (`BrowserSession.recentTabs`).
    ///   - visible: every tab on screen in any window, not only the front
    ///     one's selection. Kept whatever else is true of them: a window
    ///     behind the front one, or a split's other pane, is still being looked at.
    ///   - pressure: `.warning` shrinks the budget to `pressureBudget`;
    ///     `.critical` collapses it to the visible tabs, because the alternative
    ///     is the system killing our WebContent processes for us.
    ///   - now: when a `.until` keep-awake is measured against.
    public func keepAlive(
        live: [TabActivity],
        mru: [UUID],
        visible: Set<UUID>,
        pressure: MemoryPressure = .normal,
        now: Date = Date()
    ) -> Set<UUID> {
        // `mustStayOpen` survives memory pressure: stopping the music or
        // dropping a half-typed reply is a bug the user can see.
        var keep = Set(live.filter(\.mustStayOpen).map(\.id)).union(visible)
        // A paused song and a tab the user asked to keep awake both give way
        // to critical pressure: the alternative is macOS killing WebContent
        // processes itself, the kept tab's included, with no snapshot taken.
        if pressure != .critical {
            keep.formUnion(live.filter(\.holdsNowPlaying).map(\.id))
            keep.formUnion(live.filter { $0.keepAwake?.holds(at: now) == true }.map(\.id))
        }
        switch pressure {
        case .normal: keep.formUnion(mru.prefix(liveBudget))
        case .warning: keep.formUnion(mru.prefix(pressureBudget))
        case .critical: break
        }
        return keep
    }

    /// Tabs to tear down now: outside the keep-alive set and idle past the
    /// threshold. Under pressure the threshold does not apply.
    public func tabsToHibernate(
        live: [TabActivity],
        mru: [UUID],
        visible: Set<UUID>,
        now: Date,
        pressure: MemoryPressure = .normal
    ) -> [UUID] {
        let keep = keepAlive(live: live, mru: mru, visible: visible, pressure: pressure, now: now)
        return live
            .filter { !keep.contains($0.id) }
            .filter { pressure != .normal || now.timeIntervalSince($0.lastActiveAt) >= idleThreshold }
            .map(\.id)
    }

    /// When the ordinary sweep will put this live tab to sleep if nothing
    /// changes, never earlier than `now`; nil if it will not. Nil for a
    /// visible tab, an audible one, one with unsaved input, one holding Now
    /// Playing, one kept awake for good or one inside the live budget. A
    /// `.until` keep-awake defers the date to its end.
    ///
    /// The sweep runs every 60 s with 30 s tolerance, so the tab goes up to
    /// 90 s after this. Memory pressure can take it sooner.
    public func expectedSleep(of tab: TabActivity, mru: [UUID], visible: Set<UUID>, now: Date) -> Date? {
        guard !visible.contains(tab.id), !tab.mustStayOpen, !tab.holdsNowPlaying,
              !mru.prefix(liveBudget).contains(tab.id)
        else { return nil }
        var sleep = tab.lastActiveAt.addingTimeInterval(idleThreshold)
        switch tab.keepAwake {
        case .always: return nil
        case let .until(end): sleep = max(sleep, end)
        case nil: break
        }
        return max(sleep, now)
    }
}
