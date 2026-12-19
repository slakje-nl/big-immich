@testable import BigImmich
import ImmichAPI
import Testing

@MainActor
struct AlbumDetailsViewModelTests {
    private let albumID = AlbumID(rawValue: uniqueID("album"))
    private let albumCache = AlbumDetailCache(store: freshStore())
    private let assetsCache = AlbumAssetsCache(store: freshStore())

    private func album(_ name: String, cover: AssetID? = nil) -> Album {
        Album(id: albumID, albumName: AlbumName(rawValue: name), albumThumbnailAssetId: cover)
    }

    private func image(_ id: String) -> AlbumAsset {
        AlbumAsset(id: AssetID(rawValue: id), type: "IMAGE", durationMilliseconds: nil)
    }

    private func video(_ id: String, seconds: Int) -> AlbumAsset {
        AlbumAsset(id: AssetID(rawValue: id), type: "VIDEO", durationMilliseconds: seconds * 1000)
    }

    private func makeModel(
        cachedAlbum: Album? = nil,
        cachedAssets: [AlbumAsset]? = nil,
        serverAlbum: Album? = nil,
        serverAssets: [AlbumAsset] = []
    ) -> (AlbumDetailsViewModel, RecordingImmichClient) {
        if let cachedAlbum {
            albumCache.set(cachedAlbum)
        }
        if let cachedAssets {
            assetsCache.set(albumID: albumID, assets: cachedAssets)
        }
        let client = RecordingImmichClient(albumSummaries: [], albumAssets: [albumID: serverAssets])
        client.album = serverAlbum ?? album("album")
        let model = AlbumDetailsViewModel(
            albumID: albumID,
            immichClient: client,
            albumCache: albumCache,
            assetsCache: assetsCache
        )
        return (model, client)
    }

    // MARK: - nothing cached

    @Test func isLoadingUntilTheFirstLoadFinishes() async {
        let (model, client) = makeModel(serverAlbum: album("trip"), serverAssets: [image("1")])
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(model.isLoading)
        #expect(model.album == nil)

        client.refreshReleased = true
        await load.value

        #expect(!model.isLoading)
        #expect(model.album?.albumName.string == "trip")
        #expect(model.assets?.count == 1)
        #expect(model.errors.isEmpty)
    }

    @Test func reportsTheErrorWhenTheFirstLoadFails() async {
        let (model, client) = makeModel()
        client.refreshError = TestError()

        await model.load()

        #expect(model.errors == ["test error"])
        #expect(!model.isLoading)
        #expect(model.album == nil)
    }

    // MARK: - served from the cache, then refreshed

    @Test func showsTheCachedAlbumWithoutASpinnerBeforeTheRefreshLands() async {
        let (model, client) = makeModel(
            cachedAlbum: album("cached name"),
            cachedAssets: [image("1"), image("2")],
            serverAlbum: album("fresh name"),
            serverAssets: [image("1")]
        )
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(await waitUntil { model.album?.albumName.string == "cached name" })
        #expect(!model.isLoading)
        #expect(model.itemsCountText == "2 images")

        client.refreshReleased = true
        await load.value
    }

    @Test func showsTheRefreshedAlbumAndCounts() async {
        let (model, _) = makeModel(
            cachedAlbum: album("cached name"),
            cachedAssets: [image("1")],
            serverAlbum: album("fresh name"),
            serverAssets: [image("new"), image("1"), video("v", seconds: 30)]
        )

        await model.load()

        #expect(model.album?.albumName.string == "fresh name")
        #expect(model.itemsCountText == "2 images and 1 video")
        #expect(model.errors.isEmpty)
    }

    @Test func keepsSpinningWhenOnlyTheAlbumHeaderIsCached() async {
        let (model, client) = makeModel(cachedAlbum: album("cached name"))
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(await waitUntil { model.album != nil })
        #expect(model.isLoading)

        client.refreshReleased = true
        await load.value
        #expect(!model.isLoading)
    }

    @Test func keepsTheCachedAlbumQuietlyWhenTheRefreshFails() async {
        let (model, client) = makeModel(cachedAlbum: album("cached name"), cachedAssets: [image("1")])
        client.refreshError = TestError()

        await model.load()

        #expect(model.album?.albumName.string == "cached name")
        #expect(model.itemsCountText == "1 image")
        #expect(model.errors.isEmpty)
        #expect(!model.isLoading)
    }

    @Test func storesTheRefreshedAlbumAndAssetsForTheNextVisit() async {
        let (model, _) = makeModel(
            cachedAlbum: album("cached name"),
            cachedAssets: [image("1")],
            serverAlbum: album("fresh name"),
            serverAssets: [image("new"), image("1")]
        )

        await model.load()

        #expect(albumCache.cached(albumID: albumID)?.albumName.string == "fresh name")
        #expect(assetsCache.cached(albumID: albumID)?.map(\.id.string) == ["new", "1"])
    }

    // MARK: - hero image

    @Test func loadsTheCoverOfTheRefreshedAlbumNotTheCachedOne() async {
        let oldCover = AssetID(rawValue: uniqueID("old-cover"))
        let newCover = AssetID(rawValue: uniqueID("new-cover"))
        let (model, client) = makeModel(
            cachedAlbum: album("a", cover: oldCover),
            cachedAssets: [image("1")],
            serverAlbum: album("a", cover: newCover),
            serverAssets: [image("1")]
        )

        await model.load()

        #expect(client.requestedThumbnails == [newCover])
        #expect(model.thumbnailImage != nil)
    }

    @Test func hasNoHeroImageForAnAlbumWithoutACover() async {
        let (model, client) = makeModel(serverAlbum: album("a"), serverAssets: [image("1")])

        await model.load()

        #expect(client.requestedThumbnails.isEmpty)
        #expect(model.thumbnailImage == nil)
        #expect(model.errors.isEmpty)
    }

    // MARK: - item counts and slideshow duration

    @Test func describesTheItemCounts() async {
        let cases: [([AlbumAsset], String)] = [
            ([], "no items"),
            ([image("1")], "1 image"),
            ([image("1"), image("2")], "2 images"),
            ([video("v", seconds: 1)], "1 video"),
            ([video("v", seconds: 1), video("w", seconds: 1)], "2 videos"),
            ([image("1"), video("v", seconds: 1)], "1 image and 1 video")
        ]
        for (assets, expected) in cases {
            let (model, _) = makeModel(serverAssets: assets)
            await model.load()
            #expect(model.itemsCountText == expected)
        }
    }

    @Test func estimatesTheSlideshowDuration() async {
        // 6 images × 5 s + a 30 s video = exactly one minute.
        let sixImages = (1 ... 6).map { image("\($0)") }
        let (model, _) = makeModel(serverAssets: sixImages + [video("v", seconds: 30)])

        #expect(model.slideshowDurationText(imageInterval: 5).isEmpty, "unknown before the load")

        await model.load()

        #expect(model.slideshowDurationText(imageInterval: 5) == "1 minute")
        #expect(model.slideshowDurationText(imageInterval: 10) == "2 minutes")
    }
}
