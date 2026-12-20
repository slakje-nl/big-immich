import Foundation
import ImmichAPI
import Testing

struct HLSPlaylistParserTests {
    private let masterURL = URL(
        string: "https://immich.test/api/assets/asset-1/video/stream/main.m3u8"
    )!

    private let playlist = """
    #EXTM3U
    #EXT-X-VERSION:7
    #EXT-X-INDEPENDENT-SEGMENTS
    #EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2",VIDEO-RANGE=SDR,FRAME-RATE=29.970
    sess-abc/8/playlist.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=6750000,RESOLUTION=1280x720,CODECS="avc1.64001f,mp4a.40.2",VIDEO-RANGE=SDR,FRAME-RATE=29.970
    sess-abc/5/playlist.m3u8

    """

    @Test func parsesEveryVariant() {
        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)
        #expect(variants.count == 2)
        #expect(variants[0].heightPixels == 1080)
        #expect(variants[0].widthPixels == 1920)
        #expect(variants[0].bandwidth == 10_800_000)
        #expect(variants[0].index == 8)
        #expect(variants[1].heightPixels == 720)
        #expect(variants[1].index == 5)
    }

    @Test func resolvesRelativeURIsAgainstTheMaster() {
        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)
        #expect(
            variants[0].playlistURL.absoluteString
                == "https://immich.test/api/assets/asset-1/video/stream/sess-abc/8/playlist.m3u8"
        )
    }

    @Test func extractsSessionIDFromVariantPath() {
        #expect(
            HLSPlaylistParser.sessionID(fromVariantURI: "sess-abc/8/playlist.m3u8") == "sess-abc"
        )
        #expect(
            HLSPlaylistParser
                .sessionID(fromVariantURI: "/api/assets/x/video/stream/sess-xyz/3/playlist.m3u8") == "sess-xyz"
        )
    }

    @Test func ignoresPlaylistsWithoutVariants() {
        let empty = "#EXTM3U\n#EXT-X-VERSION:7\n"
        #expect(HLSPlaylistParser.parseVariants(playlist: empty, masterURL: masterURL).isEmpty)
    }

    @Test func pinnedQualityPicksTallestAtOrBelowTarget() {
        let stream = makeStream()
        #expect(stream.variant(forMaxHeight: 1080)?.heightPixels == 1080)
        #expect(stream.variant(forMaxHeight: 900)?.heightPixels == 720)
        #expect(stream.variant(forMaxHeight: 2160)?.heightPixels == 1080)
    }

    @Test func pinnedQualityFallsBackToShortestWhenAllAreTaller() {
        let stream = makeStream()
        #expect(stream.variant(forMaxHeight: 480)?.heightPixels == 720)
    }

    @Test func bestVariantIsTheTallest() {
        #expect(makeStream().bestVariant?.heightPixels == 1080)
    }

    @Test func missingOrMalformedAttributesBecomeZero() {
        let playlist = """
        #EXTM3U
        #EXT-X-STREAM-INF:CODECS="avc1.640028,mp4a.40.2"
        sess-abc/2/playlist.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=fast,RESOLUTION=wide
        sess-abc/1/playlist.m3u8
        """

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.map(\.index) == [2, 1])
        #expect(variants.map(\.widthPixels) == [0, 0])
        #expect(variants.map(\.heightPixels) == [0, 0])
        #expect(variants.map(\.bandwidth) == [0, 0])
    }

    @Test func readsAttributesAfterAQuotedValueWithCommas() {
        let playlist = """
        #EXT-X-STREAM-INF:CODECS="avc1.640028,mp4a.40.2", BANDWIDTH=6750000, RESOLUTION=1280X720
        sess-abc/5/playlist.m3u8
        """

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.count == 1)
        #expect(variants.first?.bandwidth == 6_750_000)
        #expect(variants.first?.widthPixels == 1280)
        #expect(variants.first?.heightPixels == 720)
    }

    @Test func numbersVariantsByPositionWhenTheURIHasNoIndex() {
        let playlist = """
        #EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080
        high.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=6750000,RESOLUTION=1280x720
        sess-abc/low/playlist.m3u8
        """

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.map(\.index) == [0, 1])
    }

    @Test func findsTheURIPastBlankLinesAndOtherTags() {
        let playlist = "#EXTM3U\r\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1920x1080\r\n\r\n"
            + "#EXT-X-SOMETHING:1\r\n  sess-abc/8/playlist.m3u8  \r\n"

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.count == 1)
        #expect(
            variants.first?.playlistURL.absoluteString
                == "https://immich.test/api/assets/asset-1/video/stream/sess-abc/8/playlist.m3u8"
        )
    }

    @Test func dropsAStreamTagWithoutAURI() {
        let playlist = """
        #EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080
        sess-abc/8/playlist.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=6750000,RESOLUTION=1280x720
        #EXT-X-ENDLIST
        """

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.map(\.heightPixels) == [1080])
    }

    @Test func aStreamTagWithoutAURIDoesNotTakeTheNextVariantsURI() {
        let playlist = """
        #EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080
        #EXT-X-STREAM-INF:BANDWIDTH=6750000,RESOLUTION=1280x720
        sess-abc/5/playlist.m3u8
        """

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.map(\.heightPixels) == [720])
        #expect(variants.map(\.index) == [5])
    }

    @Test func keepsAnAbsoluteVariantURI() {
        let playlist = """
        #EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080
        https://cdn.test/streams/sess-abc/8/playlist.m3u8
        """

        let variants = HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)

        #expect(variants.first?.playlistURL.absoluteString == "https://cdn.test/streams/sess-abc/8/playlist.m3u8")
        #expect(variants.first?.index == 8)
    }

    @Test func aURIWithoutASessionSegmentHasNoSessionID() {
        #expect(HLSPlaylistParser.sessionID(fromVariantURI: "8/playlist.m3u8") == nil)
        #expect(HLSPlaylistParser.sessionID(fromVariantURI: "playlist.m3u8") == nil)
        #expect(HLSPlaylistParser.sessionID(fromVariantURI: "") == nil)
    }

    @Test func aStreamWithoutVariantsHasNoVariantToPick() {
        let stream = HLSStream(sessionID: "sess-abc", masterURL: masterURL, authHeaders: [:], variants: [])

        #expect(stream.variant(forMaxHeight: 1080) == nil)
        #expect(stream.bestVariant == nil)
    }

    private func makeStream() -> HLSStream {
        HLSStream(
            sessionID: "sess-abc",
            masterURL: masterURL,
            authHeaders: ["x-api-key": "k"],
            variants: HLSPlaylistParser.parseVariants(playlist: playlist, masterURL: masterURL)
        )
    }
}
