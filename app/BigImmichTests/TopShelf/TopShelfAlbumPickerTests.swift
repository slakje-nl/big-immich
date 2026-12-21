import Foundation
import ImmichAPI
import KeychainHelper
import Testing

struct TopShelfAlbumPickerTests {
    /// Always the same sequence, so a "random" pick can be asserted.
    private struct FixedGenerator: RandomNumberGenerator {
        var state: UInt64 = 42

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }

    private func albums(_ count: Int) -> [AlbumSummary] {
        (1 ... count).map { album("album-\($0)") }
    }

    private func album(_ id: String, cover: String? = "cover") -> AlbumSummary {
        AlbumSummary(
            id: AlbumID(rawValue: id),
            albumName: AlbumName(rawValue: id),
            albumThumbnailAssetId: cover.map { AssetID(rawValue: $0) },
            startDate: nil,
            assetCount: nil
        )
    }

    @Test func theNewestAreTheFirstOnesInOrder() {
        let all = albums(15)

        #expect(TopShelfAlbumPicker.newest(of: all, limit: 10).map(\.id) == all.prefix(10).map(\.id))
        #expect(TopShelfAlbumPicker.newest(of: all, limit: nil).map(\.id) == all.map(\.id))
    }

    @Test func albumsWithoutACoverAreLeftOut() {
        var generator = FixedGenerator()
        let all = [album("a"), album("bare", cover: nil), album("b")]

        #expect(TopShelfAlbumPicker.newest(of: all, limit: 2).map(\.id.string) == ["a", "b"])
        #expect(
            Set(TopShelfAlbumPicker.random(of: all, using: &generator).map(\.id.string)) == ["a", "b"]
        )
    }

    @Test func aRandomPickHasTenDifferentAlbumsOfTheList() {
        var generator = FixedGenerator()
        let all = albums(30)

        let picked = TopShelfAlbumPicker.random(of: all, using: &generator)

        #expect(picked.count == 10)
        #expect(Set(picked.map(\.id)).count == 10)
        #expect(Set(picked.map(\.id)).isSubset(of: Set(all.map(\.id))))
        #expect(picked.map(\.id) != all.prefix(10).map(\.id))
    }

    @Test func aRandomPickFromAShortListHasThemAll() {
        var generator = FixedGenerator()
        let all = albums(3)

        #expect(Set(TopShelfAlbumPicker.random(of: all, using: &generator).map(\.id)) == Set(all.map(\.id)))
    }

    @Test func aFullScreenPageIsMadeForOnlyAHandfulOfAlbums() {
        #expect(TopShelfAlbumPicker.fullScreenNewestCount == 10)
    }

    @Test func theChoiceIsStoredUnderStableNames() {
        #expect(TopShelfAlbumSelection.allCases.map(\.rawValue) == ["newest", "random"])
    }
}
