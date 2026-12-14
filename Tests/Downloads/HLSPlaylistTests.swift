//
//  HLSPlaylistTests.swift
//  LunaTests
//
//  The m3u8 reader behind Download Video: a multivariant's variants and audio
//  groups, a media playlist's init section and segments, byte ranges with
//  and without an offset, relative URIs, and the two refusals, encryption
//  and a stream that has not ended.
//

import XCTest
@testable import Luna

final class HLSPlaylistTests: XCTestCase {

    private let base = URL(string: "https://cdn.example.com/video/123/multivariant.m3u8?token=abc")!

    // MARK: - Multivariant

    func testReadsVariantsAndTheirAudioGroups() throws {
        let text = """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aac",NAME="English",LANGUAGE="en",DEFAULT=YES,URI="audio/en.m3u8"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aac",NAME="Deutsch, Stereo",LANGUAGE="de",DEFAULT=NO,URI="audio/de.m3u8"
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",URI="subs/en.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2",AUDIO="aac"
        1080/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="aac"
        /abs/360/index.m3u8
        #EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=90000,URI="iframes.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=2500000
        https://other.example.net/720.m3u8
        """

        guard case let .multivariant(multivariant) = try HLS.parse(text, base: base) else { return XCTFail("not read as a multivariant") }

        XCTAssertEqual(multivariant.variants.map(\.bandwidth), [5_000_000, 800_000, 2_500_000])
        XCTAssertEqual(multivariant.variants.map(\.url.absoluteString), [
            "https://cdn.example.com/video/123/1080/index.m3u8",
            "https://cdn.example.com/abs/360/index.m3u8",
            "https://other.example.net/720.m3u8"
        ])
        XCTAssertEqual(multivariant.variants[0].resolution, HLS.Resolution(width: 1920, height: 1080))
        XCTAssertNil(multivariant.variants[2].resolution)
        XCTAssertEqual(multivariant.variants[0].audioGroup, "aac")
        XCTAssertEqual(multivariant.audio.map(\.name), ["English", "Deutsch, Stereo"], "a quoted comma split the attribute list")
        XCTAssertEqual(multivariant.audio(for: multivariant.variants[0])?.url?.absoluteString, "https://cdn.example.com/video/123/audio/en.m3u8")
        XCTAssertNil(multivariant.audio(for: multivariant.variants[2]), "a variant without a group has its audio inside")
    }

    func testAnAudioGroupWithoutAURIMeansTheAudioIsInTheVariant() throws {
        let text = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Main",DEFAULT=YES
        #EXT-X-STREAM-INF:BANDWIDTH=1000,AUDIO="a"
        v.m3u8
        """
        guard case let .multivariant(multivariant) = try HLS.parse(text, base: base) else { return XCTFail("not read as a multivariant") }
        XCTAssertNil(multivariant.audio(for: multivariant.variants[0]))
    }

    // MARK: - Media

    func testReadsSegmentsAndTheInitSection() throws {
        let text = """
        #EXTM3U
        #EXT-X-TARGETDURATION:4
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-MAP:URI="init.mp4"
        #EXTINF:4.000,
        seg0.m4s
        #EXTINF:3.5,title with, a comma
        ../other/seg1.m4s?sig=1
        #EXT-X-ENDLIST
        """

        guard case let .media(media) = try HLS.parse(text, base: base) else { return XCTFail("not read as media") }

        XCTAssertEqual(media.map?.url.absoluteString, "https://cdn.example.com/video/123/init.mp4")
        XCTAssertNil(media.map?.range)
        XCTAssertEqual(media.segments.map(\.url.absoluteString), [
            "https://cdn.example.com/video/123/seg0.m4s",
            "https://cdn.example.com/video/other/seg1.m4s?sig=1"
        ])
        XCTAssertEqual(media.duration, 7.5, accuracy: 0.001)
    }

    func testByteRangesFollowOnFromTheLastOneWhenTheyHaveNoOffset() throws {
        let text = """
        #EXTM3U
        #EXT-X-MAP:URI="all.mp4",BYTERANGE="840@0"
        #EXTINF:1,
        #EXT-X-BYTERANGE:5177@840
        all.mp4
        #EXTINF:1,
        #EXT-X-BYTERANGE:100
        all.mp4
        #EXTINF:1,
        #EXT-X-BYTERANGE:50@9000
        all.mp4
        #EXT-X-ENDLIST
        """

        guard case let .media(media) = try HLS.parse(text, base: base) else { return XCTFail("not read as media") }

        XCTAssertEqual(media.map?.range, 0 ..< 840)
        XCTAssertEqual(media.segments.map(\.range), [840 ..< 6017, 6017 ..< 6117, 9000 ..< 9050])
    }

    // MARK: - Refusals

    func testRefusesAnEncryptedPlaylist() {
        let media = """
        #EXTM3U
        #EXT-X-KEY:METHOD=AES-128,URI="https://keys.example.com/k"
        #EXTINF:4,
        seg0.ts
        #EXT-X-ENDLIST
        """
        let sampleAES = media.replacingOccurrences(of: "AES-128", with: "SAMPLE-AES")
        let multivariant = """
        #EXTM3U
        #EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI="skd://key",KEYFORMAT="com.apple.streamingkeydelivery"
        #EXT-X-STREAM-INF:BANDWIDTH=1000
        v.m3u8
        """
        for text in [media, sampleAES, multivariant] {
            XCTAssertThrowsError(try HLS.parse(text, base: base)) { error in
                XCTAssertEqual(error as? HLS.Refusal, .encrypted)
            }
        }
    }

    func testAKeyWithMethodNoneIsClear() throws {
        let text = """
        #EXTM3U
        #EXT-X-KEY:METHOD=NONE
        #EXTINF:4,
        seg0.ts
        #EXT-X-ENDLIST
        """
        guard case let .media(media) = try HLS.parse(text, base: base) else { return XCTFail("not read as media") }
        XCTAssertEqual(media.segments.count, 1)
    }

    func testRefusesALiveStream() {
        let text = """
        #EXTM3U
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:2041
        #EXTINF:6,
        seg2041.ts
        #EXTINF:6,
        seg2042.ts
        """
        XCTAssertThrowsError(try HLS.parse(text, base: base)) { error in
            XCTAssertEqual(error as? HLS.Refusal, .live)
        }
    }

    func testRefusesWhatIsNotAPlaylist() {
        for text in ["<!doctype html><html></html>", "", "#EXTM3U\n"] {
            XCTAssertThrowsError(try HLS.parse(text, base: base)) { error in
                XCTAssertEqual(error as? HLS.Refusal, .notAPlaylist, text)
            }
        }
    }
}
