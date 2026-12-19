@testable import BrowserKit
import Foundation
import Testing
import WebKit

/// §17.1: when a refresh runs, and how much of it is held at once.
@Suite("Content blocking: refresh schedule (§17.1)")
@MainActor
struct BlockingScheduleTests {

    /// A day-old list with compiled ones already attached is not worth a
    /// moment of launch: fetching, converting and compiling ~160,000 rules
    /// took Luna from 285 MB to a 589 MB peak, 16 s in.
    @Test func aDueRefreshWithListsCompiledWaitsOutTheLaunch() {
        let defaults = scratchDefaults()
        defaults.set("cafe", forKey: ContentBlocker.Key.hash(.ads))
        let blocker = ContentBlocker(
            store: WKContentRuleListStore(url: FileManager.default.temporaryDirectory.appending(path: "luna-rules/\(UUID())"))!,
            defaults: defaults
        )
        // A minute: restore and the first page are long done by then.
        #expect(blocker.launchDelay(now: Date()) >= 60)
    }

    /// And then waits for the user to stop navigating, though not for ever.
    @Test func aRefreshWaitsForAQuietSpell() {
        let now = Date()
        let quiet = ContentBlocker.quietPeriod
        #expect(ContentBlocker.quietWait(lastNavigation: nil, now: now, deferredSince: now) == 0)
        #expect(ContentBlocker.quietWait(
            lastNavigation: now.addingTimeInterval(-quiet - 1), now: now, deferredSince: now
        ) == 0)
        let busy = ContentBlocker.quietWait(lastNavigation: now.addingTimeInterval(-10), now: now, deferredSince: now)
        #expect(abs(busy - (quiet - 10)) < 0.001)
        #expect(ContentBlocker.quietWait(
            lastNavigation: now, now: now, deferredSince: now.addingTimeInterval(-ContentBlocker.longestDeferral)
        ) == 0, "a user who never pauses still gets the update")
    }

    /// Each chunk is encoded only once the one before it is compiled and let
    /// go, so a refresh holds one encoded list at a time rather than all of them.
    @Test func chunksAreEncodedAndCompiledOneAtATime() async throws {
        final class Encoded {}
        var alive: [() -> Encoded?] = []
        var held: [Int] = []
        let lists = try await ContentBlocker.compileOneAtATime([0, 1, 2]) { chunk -> Encoded in
            held.append(alive.filter { $0() != nil }.count)
            let encoded = Encoded()
            alive.append { [weak encoded] in encoded }
            _ = chunk
            return encoded
        } compile: { _, index in
            index
        }
        #expect(lists == [0, 1, 2])
        #expect(held == [0, 0, 0], "an encoded chunk was still held when the next was encoded")
        #expect(alive.allSatisfy { $0() == nil }, "an encoded chunk outlived the refresh")
    }
}
