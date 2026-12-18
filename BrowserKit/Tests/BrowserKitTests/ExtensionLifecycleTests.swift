import Foundation
import Testing
import WebKit
@testable import BrowserKit

/// When an extension's background runs, and what brings it back or sends it
/// away: started at load only when it is persistent, recovered on a backoff,
/// cycled under memory pressure or past a size.
@Suite("Extension lifecycle", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct ExtensionLifecycleTests {

    static let fixture = ExtensionInstallTests.fixtures.appending(path: "FixtureExtension")

    /// WebKit loads a service worker on demand (WKWebExtensionContext.h,
    /// `loadBackgroundContent`); starting every one at launch kept all of them,
    /// and their process, in memory in every Space for good.
    @Test func startsOnlyAPersistentBackgroundAtLoad() async throws {
        let (host, dataStore) = Self.makeHost()
        defer { Self.finish(host, dataStore) }
        var starts = 0
        host.backgroundStarter = { _ in
            starts += 1
            return true
        }

        try await host.load("lunafixture", from: Self.fixture, grants: ExtensionGrants())
        #expect(starts == 0, "a service worker was started eagerly")

        try await host.load("lunapersistent", from: try Self.persistentFixture(), grants: ExtensionGrants())
        #expect(starts == 1)
    }

    /// A background that keeps failing is taken up again after 60 s, 5 min
    /// and 30 min, then left alone: reloading it every minute for good kept a
    /// broken extension churning a process all day.
    @Test func recoveryBacksOffThenStops() async throws {
        let (host, dataStore) = Self.makeHost()
        defer { Self.finish(host, dataStore) }
        var starts = 0
        host.backgroundStarter = { _ in
            starts += 1
            return false
        }
        let start = Date()
        var clock = start
        host.now = { clock }
        try await host.load("lunafixture", from: Self.fixture, grants: ExtensionGrants())

        var reattached: [TimeInterval] = []
        for offset: TimeInterval in [0, 10, 61, 300, 361, 2000, 2161, 100_000, 10_000_000] {
            clock = start.addingTimeInterval(offset)
            let before = host.contexts["lunafixture"]
            await host.recover("lunafixture")
            if host.contexts["lunafixture"] !== before { reattached.append(offset) }
        }
        #expect(reattached == [0, 61, 361, 2161])
        #expect(starts == 0, "recovery started a service worker WebKit would load on demand")

        // Loading it again, as a reload or a switch does, starts the count over.
        try await host.load("lunafixture", from: Self.fixture, grants: ExtensionGrants())
        let before = host.contexts["lunafixture"]
        await host.recover("lunafixture")
        #expect(host.contexts["lunafixture"] !== before)
    }

    // MARK: - Helpers

    static func makeHost() -> (ExtensionHost, WKWebsiteDataStore) {
        let dataStore = WKWebsiteDataStore(forIdentifier: UUID())
        return (ExtensionHost(spaceID: UUID(), dataStore: dataStore), dataStore)
    }

    static func finish(_ host: ExtensionHost, _ dataStore: WKWebsiteDataStore) {
        host.tearDown()
        guard let identifier = dataStore.identifier else { return }
        let background = ExtensionHost.backgroundStoreIdentifier(forSpaceStore: identifier)
        Task { @MainActor in
            for id in [identifier, background] { try? await WKWebsiteDataStore.remove(forIdentifier: id) }
        }
    }

    /// A Manifest V2 background page that asks to stay in memory, which
    /// WebKit allows on macOS only.
    static func persistentFixture() throws -> URL {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("""
        {
          "manifest_version": 2,
          "name": "Luna Persistent Fixture",
          "version": "1.0",
          "background": { "scripts": ["background.js"], "persistent": true }
        }
        """.utf8).write(to: folder.appending(path: "manifest.json"))
        try Data("// Stays loaded.\n".utf8).write(to: folder.appending(path: "background.js"))
        return folder
    }
}
