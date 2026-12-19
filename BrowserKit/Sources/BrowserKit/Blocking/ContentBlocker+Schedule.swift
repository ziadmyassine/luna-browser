import Foundation

// §17.1's schedule and the compile loop, as pure functions where they can be:
// beside the class rather than in it, so the type body stays under its length
// limit, and so the timing can be asserted without waiting it out.
extension ContentBlocker {

    /// How long after launch a refresh that is due waits before starting, and
    /// then it also waits for ``quietPeriod``.
    ///
    /// Not 5 s, and not the 30 s it was: a refresh fetches, converts and
    /// compiles ~160,000 rules, and inside the launch that took Luna's own
    /// process from 285 MB to a 589 MB peak (measured, 74-tab profile, 16 s in)
    /// on top of the restore and the first page. Nothing about it is urgent:
    /// the cached lists are already attached, so the only thing waiting is a
    /// list that is at most a day stale.
    static let postLaunchDelay: TimeInterval = 60

    /// How long without a main-frame navigation counts as the user being idle.
    static let quietPeriod: TimeInterval = 60

    /// The most a busy user can hold a due refresh back once the launch delay is
    /// over, so somebody who never pauses for a minute still gets the update.
    static let longestDeferral: TimeInterval = 15 * 60

    /// How much longer a refresh that is due should wait for the user to pause.
    /// Zero once ``quietPeriod`` has passed without a navigation, or once it has
    /// been held back for ``longestDeferral``.
    static func quietWait(lastNavigation: Date?, now: Date, deferredSince: Date) -> TimeInterval {
        let left = longestDeferral - now.timeIntervalSince(deferredSince)
        guard let lastNavigation, left > 0 else { return 0 }
        return max(0, min(left, quietPeriod - now.timeIntervalSince(lastNavigation)))
    }

    /// What a machine with no compiled lists waits instead.
    ///
    /// On a first run nothing is attached and nothing is blocked, so the grace
    /// above would not be a day of staleness but half a minute of unfiltered
    /// browsing (D14: lists are never bundled).
    static let firstRunDelay: TimeInterval = 5

    /// How long to wait before refreshing, given when the last one landed.
    ///
    /// ``refreshInterval`` gates the refresh, not just the delay: a launch
    /// inside the 24 hours that sleeps a minute and re-fetches anyway only
    /// saves the compile of an unchanged list. Upstream rebuilds several times a
    /// day, so on a machine that relaunches Luna often that is the full fetch,
    /// convert and compile minutes after the last — ~1.8 MB down and three
    /// multi-second compiles, most of them for nothing.
    ///
    /// Pure, and separate from the task that sleeps on it, so the schedule can
    /// be asserted without waiting a day for it.
    /// - Parameter grace: how long to wait when a refresh is due — see
    ///   ``postLaunchDelay`` and ``firstRunDelay``.
    static func refreshDelay(
        since last: Date?,
        now: Date,
        interval: TimeInterval,
        grace: TimeInterval = postLaunchDelay
    ) -> TimeInterval {
        let elapsed = now.timeIntervalSince(last ?? .distantPast)
        guard elapsed < interval else { return grace }
        // Not due. Sleep out the remainder rather than refreshing early — a
        // session that lives that long still gets its daily update.
        return max(grace, interval - elapsed)
    }

    /// True when some category has a compiled list cached from a previous run.
    ///
    /// Read from the hashes rather than from `compiled`, because `loadCached()`
    /// is a `Task` and this is called from `start()` on the way past it: the
    /// dictionary is reliably empty here whether or not the store has anything.
    var hasCachedLists: Bool {
        Category.allCases.contains { defaults.string(forKey: Key.hash($0)) != nil }
    }

    /// How long after `start` the first refresh waits.
    func launchDelay(now: Date) -> TimeInterval {
        // Lists converted by an older converter are due now, not a day after
        // they were fetched: a fix to the conversion otherwise waited out the
        // rest of the 24 hours on the lists it fixes.
        let current = defaults.string(forKey: Key.revision) == FilterListConverter.revision
        return Self.refreshDelay(
            since: current ? defaults.object(forKey: Key.lastRefresh) as? Date : nil,
            now: now,
            interval: refreshInterval,
            grace: hasCachedLists ? Self.postLaunchDelay : Self.firstRunDelay
        )
    }

    /// Encodes a chunk, compiles it and lets its JSON go before encoding the
    /// next, so a refresh holds one encoded chunk rather than all of them.
    static func compileOneAtATime<Chunk: Sendable, Encoded, List>(
        _ chunks: [Chunk],
        encode: (Chunk) async throws -> Encoded,
        compile: (Encoded, Int) async throws -> List
    ) async throws -> [List] {
        var lists: [List] = []
        for (index, chunk) in chunks.enumerated() {
            lists.append(try await compile(try await encode(chunk), index))
        }
        return lists
    }

    nonisolated static func encode(_ chunk: [ContentRule]) throws -> String {
        try autoreleasepool {
            guard let json = String(bytes: try JSONEncoder().encode(chunk), encoding: .utf8) else {
                throw Failure.notUTF8
            }
            return json
        }
    }
}
