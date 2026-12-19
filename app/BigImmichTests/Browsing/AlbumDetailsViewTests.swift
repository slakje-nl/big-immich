@testable import BigImmich
import ImmichAPI
import Testing
import UIKit

/// The album details screen on screen. Its content is covered by
/// `AlbumDetailsViewModelTests`; this checks the view is wired to its model: shown from the
/// cache, it runs the refresh and ends up with the refreshed album's hero image.
@MainActor
struct AlbumDetailsViewTests {
    @Test func refreshesAnAlbumServedFromTheCache() async {
        let albumID = AlbumID(rawValue: uniqueID("album"))
        let oldCover = AssetID(rawValue: uniqueID("old-cover"))
        let newCover = AssetID(rawValue: uniqueID("new-cover"))
        let cachedAsset = AlbumAsset.dummy(id: uniqueID("asset-a"))
        let newAsset = AlbumAsset.dummy(id: uniqueID("asset-new"))

        let albumCache = AlbumDetailCache(store: freshStore())
        let assetsCache = AlbumAssetsCache(store: freshStore())
        albumCache.set(Album(
            id: albumID,
            albumName: AlbumName(rawValue: "cached name"),
            albumThumbnailAssetId: oldCover
        ))
        assetsCache.set(albumID: albumID, assets: [cachedAsset])
        let client = RecordingImmichClient(
            albumSummaries: [],
            albumAssets: [albumID: [newAsset, cachedAsset]]
        )
        client.album = Album(
            id: albumID,
            albumName: AlbumName(rawValue: "fresh name"),
            albumThumbnailAssetId: newCover
        )

        let window = show(AlbumDetailsView(
            albumID: albumID,
            initialyFocusedButton: .slideshow,
            startSlideshow: {},
            viewAssets: {},
            onExit: {},
            immichClient: client,
            albumCache: albumCache,
            assetsCache: assetsCache
        ))
        defer { window.isHidden = true }

        #expect(await waitUntil { client.requestedThumbnails.contains(newCover) })
        #expect(!client.requestedThumbnails.contains(oldCover))
        #expect(await waitUntil {
            albumCache.cached(albumID: albumID)?.albumName.string == "fresh name"
        })
        #expect(await waitUntil {
            assetsCache.cached(albumID: albumID)?.map(\.id) == [newAsset.id, cachedAsset.id]
        })
    }
}
