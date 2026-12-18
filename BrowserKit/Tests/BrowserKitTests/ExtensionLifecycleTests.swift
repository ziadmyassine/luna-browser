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
