//
//  KeptAwakeMarkTests.swift
//  LunaTests
//
//  The cup in a kept-awake tab's trailing slot: the lowest claim on the slot,
//  a mark rather than a button, and read out with the row's title.
//

import AppKit
import XCTest
@testable import Luna

@MainActor
final class KeptAwakeMarkTests: XCTestCase {

    private typealias Trailing = SidebarRowContent.Trailing

    private func resolve(
        hovered: Bool = false,
        needsYou: Bool = false,
        agentWorking: Bool = false,
        devices: Trailing? = nil,
        audible: Bool = false,
        muted: Bool = false,
        keptAwake: Bool = false
    ) -> Trailing {
        Trailing.Claims(
            hovered: hovered, needsYou: needsYou, agentWorking: agentWorking,
            devices: devices, audible: audible, muted: muted, keptAwake: keptAwake
        ).winner
    }

    func testTheCupTakesAnOtherwiseEmptySlot() {
        XCTAssertEqual(resolve(keptAwake: true), .keptAwake)
        XCTAssertEqual(resolve(), Trailing.none)
    }

    /// Sound, the camera and an agent all win the slot, and hovering the row
    /// turns it into Close as on every row.
    func testEverythingElseOutranksTheCup() {
        XCTAssertEqual(resolve(audible: true, keptAwake: true), .audio(muted: false))
        XCTAssertEqual(resolve(muted: true, keptAwake: true), .audio(muted: true))
        XCTAssertEqual(resolve(devices: .devices(camera: true), keptAwake: true), .devices(camera: true))
        XCTAssertEqual(resolve(agentWorking: true, keptAwake: true), .agent(needsYou: false))
        XCTAssertEqual(resolve(needsYou: true, keptAwake: true), .agent(needsYou: true))
        XCTAssertEqual(resolve(hovered: true, audible: true, keptAwake: true), .close)
    }

    /// A mark: no button for VoiceOver to land on and nothing for a click to
    /// hit, and the row itself says it is kept awake.
    func testTheCupIsAMarkAndTheRowSaysKeptAwake() {
        let row = SidebarRowView(frame: NSRect(x: 0, y: 0, width: 280, height: Tokens.Metric.rowHeight))
        row.configure(SidebarRowContent(title: "Inbox (12) – Gmail", trailing: .keptAwake, keptAwake: true))
        row.layoutSubtreeIfNeeded()

        XCTAssertFalse(row.trailing.isHidden)
        XCTAssertFalse(row.trailing.isAccessibilityElement())
        XCTAssertEqual(row.accessibilityLabel(), "Inbox (12) – Gmail, kept awake")
        let centre = NSPoint(x: row.trailing.frame.midX, y: row.trailing.frame.midY)
        // The row stands at the origin, so its superview's coordinates are its own.
        XCTAssertTrue(row.hitTest(centre) === row, "the cup took the click")

        // Another claim on the slot keeps the words: VoiceOver does not hover.
        row.configure(SidebarRowContent(title: "Inbox (12) – Gmail", trailing: .audio(muted: false), keptAwake: true))
        XCTAssertEqual(row.accessibilityLabel(), "Inbox (12) – Gmail, kept awake")
        row.configure(SidebarRowContent(title: "Inbox (12) – Gmail"))
        XCTAssertEqual(row.accessibilityLabel(), "Inbox (12) – Gmail")
    }
}
