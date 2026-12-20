@testable import BigImmich
import ImmichAPI
import Testing
import UIKit

/// The asset grid on screen. What the list contains is covered by
/// `AlbumAssetsViewModelTests`; this covers what only the rendered grid decides: that each
/// cell ends up with the thumbnail of the asset it shows once a refresh changes the list it
/// was painted with from the cache.
@MainActor
struct AlbumAssetsViewTests {
    @Test func loadsTheThumbnailOfAnAssetAddedByTheRefresh() async {
        let albumID = AlbumID(rawValue: uniqueID("album"))
        let assetA = AlbumAsset.dummy(id: uniqueID("asset-a"))
        let assetB = AlbumAsset.dummy(id: uniqueID("asset-b"))
        let newAsset = AlbumAsset.dummy(id: uniqueID("asset-new"))

        // The cache knows two assets; the album has since gained one, listed first, which
        // shifts every cached asset one cell along.
        let cache = AlbumAssetsCache(store: freshStore())
        cache.set(albumID: albumID, assets: [assetA, assetB])
        let client = RecordingImmichClient(
            albumSummaries: [],
            albumAssets: [albumID: [newAsset, assetA, assetB]]
        )
        client.refreshReleased = false

        let window = show(AlbumAssetsView(
            albumID: albumID,
            initialAssetID: nil,
            startSlideshow: { _ in },
            onExit: {},
            immichClient: client,
            assetsCache: cache
        ))
        defer { window.isHidden = true }

        #expect(await waitUntil {
            client.requestedThumbnails.contains(assetA.id) && client.requestedThumbnails.contains(assetB.id)
        })
        #expect(!client.requestedThumbnails.contains(newAsset.id))

        client.refreshReleased = true

        #expect(
            await waitUntil { client.requestedThumbnails.contains(newAsset.id) },
            "the new asset's cell kept showing the thumbnail of the asset it displaced"
        )
    }

    @Test func fetchesTheAssetsAgainWhenTheAppComesBackFromTheBackground() async {
        let albumID = AlbumID(rawValue: uniqueID("album"))
        let assetA = AlbumAsset.dummy(id: uniqueID("asset-a"))
        let newAsset = AlbumAsset.dummy(id: uniqueID("asset-new"))
        let client = RecordingImmichClient(albumSummaries: [], albumAssets: [albumID: [assetA]])
        let appPhase = AppPhase()

        let window = show(
            AlbumAssetsView(
                albumID: albumID,
                initialAssetID: nil,
                startSlideshow: { _ in },
                onExit: {},
                immichClient: client,
                assetsCache: AlbumAssetsCache(store: freshStore())
            ),
            appPhase: appPhase
        )
        defer { window.isHidden = true }
        #expect(await waitUntil { client.requestedThumbnails.contains(assetA.id) })

        // A photo is added to the album while the app sits in the background.
        client.albumAssetsNow = [albumID: [newAsset, assetA]]
        await appPhase.leaveAndComeBack()

        #expect(
            await waitUntil { client.requestedThumbnails.contains(newAsset.id) },
            "the grid kept the list it had before the app went to the background"
        )
    }
}
