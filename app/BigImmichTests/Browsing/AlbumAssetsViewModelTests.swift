@testable import BigImmich
import ImmichAPI
import Testing

@MainActor
struct AlbumAssetsViewModelTests {
    private let albumID = AlbumID(rawValue: "album")
    private let cache = AlbumAssetsCache(store: freshStore())

    private func makeModel(
        cached: [String]?,
        server: [String]
    ) -> (AlbumAssetsViewModel, RecordingImmichClient) {
        if let cached {
            cache.set(albumID: albumID, assets: cached.map { AlbumAsset.dummy(id: $0) })
        }
        let client = RecordingImmichClient(
            albumSummaries: [],
            albumAssets: [albumID: server.map { AlbumAsset.dummy(id: $0) }]
        )
        let model = AlbumAssetsViewModel(albumID: albumID, immichClient: client, assetsCache: cache)
        return (model, client)
    }

    private func ids(_ model: AlbumAssetsViewModel) -> [String]? {
        model.state.loadedValue?.map(\.id.string)
    }

    // MARK: - nothing cached

    @Test func isLoadingUntilTheFirstLoadFinishes() async {
        let (model, client) = makeModel(cached: nil, server: ["1", "2"])
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(await waitUntil { model.state.isLoading })

        client.refreshReleased = true
        await load.value

        #expect(ids(model) == ["1", "2"])
    }

    @Test func failsWhenTheFirstLoadFails() async {
        let (model, client) = makeModel(cached: nil, server: [])
        client.refreshError = TestError()

        await model.load()

        #expect(model.state.failureMessage == "test error")
    }

    // MARK: - served from the cache, then refreshed

    @Test func showsTheCachedAssetsBeforeTheRefreshLands() async {
        let (model, client) = makeModel(cached: ["1", "2"], server: ["1"])
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(await waitUntil { ids(model) == ["1", "2"] })

        client.refreshReleased = true
        await load.value
    }

    @Test func showsANewAssetAfterTheRefresh() async {
        let (model, _) = makeModel(cached: ["1", "2"], server: ["new", "1", "2"])

        await model.load()

        #expect(ids(model) == ["new", "1", "2"])
    }

    @Test func dropsARemovedAssetAfterTheRefresh() async {
        let (model, _) = makeModel(cached: ["1", "2", "3"], server: ["1", "3"])

        await model.load()

        #expect(ids(model) == ["1", "3"])
    }

    @Test func followsAReorderAfterTheRefresh() async {
        let (model, _) = makeModel(cached: ["1", "2"], server: ["2", "1"])

        await model.load()

        #expect(ids(model) == ["2", "1"])
    }

    @Test func keepsTheCachedAssetsWhenTheRefreshFails() async {
        let (model, client) = makeModel(cached: ["1"], server: [])
        client.refreshError = TestError()

        await model.load()

        #expect(ids(model) == ["1"])
    }

    @Test func storesTheRefreshedAssetsForTheNextVisit() async {
        let (model, _) = makeModel(cached: ["1"], server: ["new", "1"])

        await model.load()

        #expect(cache.cached(albumID: albumID)?.map(\.id.string) == ["new", "1"])
    }
}
