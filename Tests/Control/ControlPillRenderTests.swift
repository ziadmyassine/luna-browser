//
//  ControlPillRenderTests.swift
//  LunaTests
//
//  Draws the activity pill in each corner, over a light and a dark page,
//  working and paused, into PNGs with the measured frames beside them as
//  HTML, for a design check by eye and by the audit script. Runs only when
//  `LUNA_RENDER_DIR` names a folder (`TEST_RUNNER_LUNA_RENDER_DIR` through
//  `xcodebuild`); the test host keeps its windows off every screen.
//

import AppKit
import XCTest
@testable import Luna

@MainActor
final class ControlPillRenderTests: XCTestCase {

    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        UserDefaults.standard.removeObject(forKey: ControlPillCorner.defaultsKey)
        super.tearDown()
    }

    func testRenderEveryCorner() throws {
        guard let path = ProcessInfo.processInfo.environment["LUNA_RENDER_DIR"] else {
            throw XCTSkip("set LUNA_RENDER_DIR to render the pill")
        }
        let folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pages: [(String, NSColor)] = [("light", .white), ("dark", NSColor(white: 0.12, alpha: 1))]
        for corner in ControlPillCorner.allCases {
            for (tone, colour) in pages {
                for front in [ControlActivity.Front.working, .paused] {
                    let name = "pill-\(corner.rawValue)-\(tone)-\(front == .working ? "working" : "paused")"
                    try render(corner: corner, page: colour, front: front, to: folder.appending(path: name))
                }
            }
        }
    }

    private func render(corner: ControlPillCorner, page: NSColor, front: ControlActivity.Front, to base: URL) throws {
        ControlPillCorner.stored = corner
        let size = NSSize(width: 900, height: 560)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        root.layer?.backgroundColor = page.cgColor
        window.contentView = root
        let surface = ControlSurfaceView(frame: root.bounds)
        surface.autoresizingMask = [.width, .height]
        surface.topInset = 52
        root.addSubview(surface)
        surface.setPageColour(page)
        window.orderFront(nil)
        let item = ControlActivity.Shown(
            entry: ControlActivity.entry(
                for: .navigate(.url(try XCTUnwrap(URL(string: "https://developer.apple.com/account")))),
                agent: "a", client: "Claude Code", appID: "claude-code"
            ),
            name: "Release notes", working: true, front: front
        )
        let other = ControlActivity.Shown(
            entry: ControlActivity.entry(for: .pageText, agent: "b", client: "Codex", appID: "codex"),
            name: "Flights", working: true
        )
        surface.showActivity([item, other]) { _, _ in }
        RunLoop.main.run(until: Date() + 0.5)
        surface.layoutSubtreeIfNeeded()
        root.displayIfNeeded()

        let rep = try XCTUnwrap(capture(window))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: base.appendingPathExtension("png"))
        try html(of: surface, page: page, image: base.lastPathComponent + ".png")
            .write(to: base.appendingPathExtension("html"), atomically: true, encoding: .utf8)
    }

    /// The window as the window server composites it. `cacheDisplay` draws
    /// Liquid Glass as its flat light fallback whatever the appearance, which
    /// showed white text on white over a dark page. A process may read its
    /// own windows without the screen-recording permission; the function is
    /// obsoleted in the SDK, so it is looked up at run time.
    private func capture(_ window: NSWindow) -> NSBitmapImageRep? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return nil }
        let including: UInt32 = 1 << 3, bestResolution: UInt32 = 1 << 3, ignoringFraming: UInt32 = 1 << 0
        let image = unsafeBitCast(symbol, to: Capture.self)(
            .null, including, UInt32(window.windowNumber), ignoringFraming | bestResolution
        )
        return image.map { NSBitmapImageRep(cgImage: $0.takeRetainedValue()) }
    }

    /// The pills' measured frames, laid over the PNG as boxes the audit
    /// script can read: each pill, and the icon, words, chevron and Take Over
    /// inside it, at their sizes, radii and type.
    private func html(of surface: ControlSurfaceView, page: NSColor, image: String) -> String {
        func css(_ colour: NSColor?, in view: NSView) -> String {
            var out = "transparent"
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                guard let rgb = colour?.usingColorSpace(.sRGB) else { return }
                out = String(
                    format: "rgba(%d,%d,%d,%.3f)", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255),
                    Int(rgb.blueComponent * 255), rgb.alphaComponent
                )
            }
            return out
        }
        func box(_ view: NSView) -> String {
            let frame = surface.convert(view.bounds, from: view)
            return String(format: "left:%.1fpx;top:%.1fpx;width:%.1fpx;height:%.1fpx;", frame.minX, frame.minY, frame.width, frame.height)
        }
        var body = ""
        for pill in surface.activityPills {
            let glass = css(page.blended(withFraction: 0.1, of: .gray), in: pill)
            body += "<div class=\"pill\" style=\"\(box(pill))border-radius:\(pill.bounds.height / 2)px;background:\(glass)\"></div>"
            // Take Over draws its title in a field of its own; it is the
            // button below.
            for case let field as NSTextField in descendants(of: pill)
            where !field.isHiddenOrHasHiddenAncestor && !field.isDescendant(of: pill.takeOver) {
                let size = field.font?.pointSize ?? 13
                body += "<span class=\"text\" style=\"\(box(field))font-size:\(size)px;color:\(css(field.textColor, in: field))\">"
                body += "\(field.stringValue)</span>"
            }
            for case let image as NSImageView in descendants(of: pill) where !image.isHiddenOrHasHiddenAncestor {
                body += "<div class=\"glyph\" style=\"\(box(image))\"></div>"
            }
            if !pill.takeOver.isHidden {
                let button = pill.takeOver
                let fill = css(button.layer?.backgroundColor.flatMap(NSColor.init(cgColor:)), in: button)
                body += "<button style=\"\(box(button))border-radius:\(button.bounds.height / 2)px;font-size:13px;background:\(fill);"
                body += "color:\(css(Tokens.Text.primary, in: button))\">\(button.title)</button>"
            }
        }
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><style>
        body{margin:0;position:relative;width:\(Int(surface.bounds.width))px;height:\(Int(surface.bounds.height))px;
        background:\(css(page, in: surface));font-family:-apple-system}
        .shot{position:absolute;left:0;top:0;width:100%;height:100%;opacity:.35}
        .pill,.text,.glyph,button{position:absolute;box-sizing:border-box;margin:0;padding:0;border:0;white-space:nowrap;overflow:hidden}
        .text{line-height:1}
        </style></head><body><img class="shot" src="\(image)" alt="">\(body)</body></html>
        """
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
