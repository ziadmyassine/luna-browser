//
//  VideoPicker.swift
//  Luna
//
//  Which quality of the page's video to download: one row per quality, and
//  a click starts it. Built from `SiteSettingsPanel` like `LinkPicker`, and
//  stood on the Downloads button, where the file then appears. A page with
//  more than one video shows one band of qualities for each.
//

import AppKit

@MainActor
enum VideoPicker {

    static let controller: SiteSettingsController = {
        let controller = SiteSettingsController()
        controller.label = String(localized: "Download Video")
        return controller
    }()

    enum Glyph {
        static let header = "film"
        static let quality = "arrow.down"
        static let all = [header, quality]
    }

    static func content(for offers: [VideoOffer], start: @escaping (VideoQuality) -> Void) -> SiteSettingsContent {
        var content = SiteSettingsContent(heading: String(localized: "Download Video"))
        content.symbol = Glyph.header
        content.actions = offers.map { offer in
            offer.qualities.map { quality in
                .init(title: quality.title, symbol: Glyph.quality) { start(quality) }
            }
        }
        return content
    }

    /// Opens the picker on the Downloads button, or closes it.
    static func present(
        _ offers: [VideoOffer],
        in window: NSWindow,
        from anchor: NSView,
        edge: PopoutEdge,
        start: @escaping (VideoQuality) -> Void
    ) {
        controller.toggle(in: window, from: anchor, edge: edge, content: content(for: offers, start: start))
    }
}

extension PageToast {

    /// Download Video on a page that loaded no HLS playlist.
    static let noVideo = PageToast(symbol: VideoPicker.Glyph.header, text: String(localized: "No video found on this page"))

    /// Download Video on a stream it will not fetch, and why.
    static func videoRefused(_ refusal: HLS.Refusal) -> PageToast {
        let text = switch refusal {
        case .encrypted: String(localized: "Can’t download a copy-protected video")
        case .live: String(localized: "Can’t download a live stream")
        case .unreadable, .notAPlaylist: String(localized: "Couldn’t read this video")
        }
        return PageToast(symbol: VideoPicker.Glyph.header, text: text)
    }
}
