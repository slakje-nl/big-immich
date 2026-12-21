import Foundation

/// Kept apart from the Top Shelf extension so it can be tested.
public enum TopShelfAlbumPicker {
    /// tvOS loads a full-screen image for every page, so not the whole library.
    public static let fullScreenNewestCount = 10
    public static let randomAlbumCount = 10

    /// Albums without a cover are left out: there would be nothing to show for them.
    /// `albums` is expected newest first; `limit` of `nil` keeps them all.
    public static func newest(of albums: [AlbumSummary], limit: Int?) -> [AlbumSummary] {
        let withCover = albums.filter { $0.albumThumbnailAssetId != nil }
        guard let limit else { return withCover }
        return Array(withCover.prefix(limit))
    }

    public static func random(
        of albums: [AlbumSummary],
        count: Int = randomAlbumCount,
        using generator: inout some RandomNumberGenerator
    ) -> [AlbumSummary] {
        let withCover = albums.filter { $0.albumThumbnailAssetId != nil }
        return Array(withCover.shuffled(using: &generator).prefix(count))
    }
}
