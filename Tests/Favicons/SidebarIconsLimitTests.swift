//
//  SidebarIconsLimitTests.swift
//  LunaTests
//
//  `SidebarIcons` holds a decoded image per host for the life of the app, so
//  without a bound every site ever drawn in the sidebar stays in memory.
//

import XCTest
@testable import BrowserKit
@testable import Luna

@MainActor
final class SidebarIconsLimitTests: XCTestCase {

    func testTheCacheKeepsTheMostRecentlyDrawnHostsUpToItsLimit() async throws {
        // In memory only, and roomier than the test needs, so every host has bytes to decode.
        let service = FaviconService(directory: nil, memoryLimit: 400)
        let icons = SidebarIcons(service: service)
        let png = try XCTUnwrap(FaviconService.png(from: Self.png()))
        let hosts = (0 ..< 300).map { "site\($0).example" }
        for host in hosts { await service.remember(png, for: host) }
        func url(_ index: Int) throws -> URL { try XCTUnwrap(URL(string: "https://\(hosts[index])/")) }

        for index in 0 ..< SidebarIcons.limit { _ = try icons.favicon(for: url(index)) }
        // Drawn again before the rest arrive: least recently used is not first in.
        let first = try XCTUnwrap(icons.favicon(for: url(0)))
        for index in SidebarIcons.limit ..< hosts.count { _ = try icons.favicon(for: url(index)) }

        XCTAssertLessThanOrEqual(icons.cachedCount, SidebarIcons.limit)
        XCTAssertEqual(SidebarIcons.limit, 256)
        XCTAssertTrue(icons.isCached(hosts[299]), "the newest host was dropped")
        XCTAssertTrue(icons.isCached(hosts[0]), "a host drawn recently was dropped for being old")
        XCTAssertFalse(icons.isCached(hosts[1]), "the least recently drawn host was kept")
        XCTAssertTrue(try icons.favicon(for: url(0)) === first, "a kept host was decoded again")
    }

    private static func png() throws -> Data {
        let image = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        return try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }
}
