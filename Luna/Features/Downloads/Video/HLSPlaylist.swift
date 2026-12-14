//
//  HLSPlaylist.swift
//  Luna
//
//  The m3u8 reader behind Download Video (RFC 8216): a multivariant playlist's
//  variants and audio renditions, a media playlist's init section and
//  segments with their byte ranges. Pure, so it is tested on text alone.
//
//  It also draws the two lines a grab never crosses: a playlist with a key
//  (`EXT-X-KEY` other than `METHOD=NONE`, or any `EXT-X-SESSION-KEY`) is
//  protected content and refused whole, and a media playlist without
//  `EXT-X-ENDLIST` is a live stream with no end to fetch to.
//

import Foundation

enum HLS {

    struct Resolution: Equatable, Sendable {
        let width: Int
        let height: Int
    }

    /// One quality a multivariant offers: `url` is its media playlist.
    struct Variant: Equatable, Sendable {
        let url: URL
        let bandwidth: Int
        let resolution: Resolution?
        /// `AUDIO`: the group whose rendition plays beside it.
        let audioGroup: String?
    }

    /// An `EXT-X-MEDIA` of `TYPE=AUDIO`. No `url` means the audio is muxed
    /// into the variants that name the group.
    struct Rendition: Equatable, Sendable {
        let groupID: String
        let name: String
        let url: URL?
        let isDefault: Bool
    }

    struct Multivariant: Equatable, Sendable {
        let variants: [Variant]
        let audio: [Rendition]

        /// The separate audio `variant` plays with: its group's default
        /// rendition, else the group's first. Nil when it carries its own.
        func audio(for variant: Variant) -> Rendition? {
            let group = audio.filter { $0.groupID == variant.audioGroup && $0.url != nil }
            return group.first(where: \.isDefault) ?? group.first
        }
    }

    /// A media segment or an init section. `range` is the bytes of `url`
    /// it is, from `EXT-X-BYTERANGE` or the map's `BYTERANGE`.
    struct Segment: Equatable, Sendable {
        let url: URL
        let range: Range<Int64>?
        let duration: Double
    }

    struct Media: Equatable, Sendable {
        /// `EXT-X-MAP`: the fMP4 init section the segments follow.
        let map: Segment?
        let segments: [Segment]

        var duration: Double { segments.reduce(0) { $0 + $1.duration } }
    }

    enum Playlist: Equatable, Sendable {
        case multivariant(Multivariant)
        case media(Media)
    }

    enum Refusal: Error, Equatable {
        case notAPlaylist
        case encrypted
        case live
        /// Fetched but not something a grab can join: a failed fetch, or a
        /// media playlist that switches init sections part-way.
        case unreadable
    }

    static func parse(_ text: String, base: URL) throws(Refusal) -> Playlist {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces.union(["\u{FEFF}"])) }
            .filter { !$0.isEmpty }
        guard lines.first?.hasPrefix("#EXTM3U") == true else { throw .notAPlaylist }
        var reader = Reader(base: base)
        for line in lines.dropFirst() {
            if line.hasPrefix("#") { try reader.tag(line) } else { reader.uri(line) }
        }
        return try reader.playlist()
    }

    /// A playlist read line by line: a tag sets what the next URI line is.
    private struct Reader {
        let base: URL
        var variants: [Variant] = []
        var audio: [Rendition] = []
        var segments: [Segment] = []
        var map: Segment?
        var isEnded = false
        var pendingVariant: [String: String]?
        var pendingDuration: Double?
        var pendingRange: (length: Int64, offset: Int64?)?
        /// Where a byte range without an offset starts: after the last one.
        var rangeEnd: Int64 = 0

        init(base: URL) {
            self.base = base
        }

        mutating func uri(_ line: String) {
            guard let url = resolve(line) else { return }
            if let attributes = pendingVariant {
                variants.append(Variant(
                    url: url,
                    bandwidth: attributes["BANDWIDTH"].flatMap(Int.init) ?? 0,
                    resolution: attributes["RESOLUTION"].flatMap(resolution),
                    audioGroup: attributes["AUDIO"]
                ))
                pendingVariant = nil
                return
            }
            let range = pendingRange.map { range in
                let start = range.offset ?? rangeEnd
                return start ..< start + range.length
            }
            if let range { rangeEnd = range.upperBound }
            segments.append(Segment(url: url, range: range, duration: pendingDuration ?? 0))
            pendingDuration = nil
            pendingRange = nil
        }

        mutating func tag(_ line: String) throws(Refusal) {
            let (tag, value) = split(line)
            switch tag {
            case "#EXT-X-KEY", "#EXT-X-SESSION-KEY":
                if (attributes(value)["METHOD"] ?? "NONE").uppercased() != "NONE" { throw .encrypted }
            case "#EXT-X-STREAM-INF":
                pendingVariant = attributes(value)
            case "#EXT-X-MEDIA":
                rendition(attributes(value))
            case "#EXT-X-MAP":
                try initSection(attributes(value))
            case "#EXTINF":
                pendingDuration = value.split(separator: ",", maxSplits: 1).first.flatMap { Double($0) }
            case "#EXT-X-BYTERANGE":
                pendingRange = byteRange(value)
            case "#EXT-X-ENDLIST":
                isEnded = true
            default:
                break
            }
        }

        private mutating func rendition(_ attributes: [String: String]) {
            guard attributes["TYPE"]?.uppercased() == "AUDIO" else { return }
            audio.append(Rendition(
                groupID: attributes["GROUP-ID"] ?? "",
                name: attributes["NAME"] ?? "",
                url: attributes["URI"].flatMap(resolve),
                isDefault: attributes["DEFAULT"]?.uppercased() == "YES"
            ))
        }

        private mutating func initSection(_ attributes: [String: String]) throws(Refusal) {
            guard let url = attributes["URI"].flatMap(resolve) else { return }
            let range: Range<Int64>? = attributes["BYTERANGE"].flatMap(byteRange).map { part in
                let start = part.offset ?? 0
                return start ..< start + part.length
            }
            let next = Segment(url: url, range: range, duration: 0)
            // Joined as one file, segments after a second init section would
            // be read with the first one's tracks.
            if let map, map != next { throw .unreadable }
            map = next
        }

        func playlist() throws(Refusal) -> Playlist {
            if !variants.isEmpty { return .multivariant(Multivariant(variants: variants, audio: audio)) }
            guard !segments.isEmpty else { throw .notAPlaylist }
            guard isEnded else { throw .live }
            return .media(Media(map: map, segments: segments))
        }

        private func resolve(_ uri: String) -> URL? {
            URL(string: uri, relativeTo: base)?.absoluteURL
        }
    }

    // MARK: - Pieces of a line

    private static func split(_ line: String) -> (tag: String, value: String) {
        guard let colon = line.firstIndex(of: ":") else { return (line, "") }
        return (String(line[..<colon]), String(line[line.index(after: colon)...]))
    }

    /// `KEY=value,KEY="quoted, with commas"`, quotes taken off.
    static func attributes(_ list: String) -> [String: String] {
        var result: [String: String] = [:]
        var key = ""
        var value = ""
        var inKey = true
        var inQuotes = false
        for character in list {
            switch character {
            case "=" where inKey:
                inKey = false
            case "\"" where !inKey:
                inQuotes.toggle()
            case "," where !inQuotes:
                if !key.isEmpty { result[key.trimmingCharacters(in: .whitespaces).uppercased()] = value }
                key = ""
                value = ""
                inKey = true
            default:
                if inKey { key.append(character) } else { value.append(character) }
            }
        }
        if !key.isEmpty { result[key.trimmingCharacters(in: .whitespaces).uppercased()] = value }
        return result
    }

    /// `length[@offset]`.
    private static func byteRange(_ value: String) -> (length: Int64, offset: Int64?)? {
        let parts = value.split(separator: "@")
        guard let length = parts.first.flatMap({ Int64($0) }), length > 0 else { return nil }
        return (length, parts.count > 1 ? Int64(parts[1]) : nil)
    }

    private static func resolution(_ value: String) -> Resolution? {
        let parts = value.lowercased().split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Resolution(width: parts[0], height: parts[1])
    }
}
